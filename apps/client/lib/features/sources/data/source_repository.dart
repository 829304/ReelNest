import 'dart:async';

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../domain/smb_location.dart';
import '../../../platform/windows_smb_connection.dart';
import '../../../domain/remote_media_metadata.dart';
import '../../../domain/library_health.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_options.dart';
import '../../../domain/source_scan.dart';
import '../../metadata/data/tmdb_artwork_store.dart';
import '../../settings/domain/local_cover_settings.dart';
import 'local_video_cover_generator.dart';
import 'media_index_sql.dart';
import 'remote_index_writer.dart';
import '../../../domain/source_add_result.dart';
import '../../../sources/source_adapter.dart';
import '../../../sources/filesystem/file_source_adapter.dart';
import '../../../sources/ftp/ftp_source_adapter.dart';
import '../../../platform/directory_safety.dart';
import '../../../platform/path_identity.dart';
import '../../../platform/macos_directory_grants.dart';
import '../../../storage/library_database.dart';
import '../../playback/data/playback_repository.dart';

String _newId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String _mediaServerLocation(String value, MediaSourceKind kind) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !kind.isRemoteVideoSource ||
      uri.scheme != kind.name ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 1) {
    throw const SourceFailure('远程媒体源标识无效。');
  }
  return uri.toString();
}

class SourceRepository {
  SourceRepository({
    required this.database,
    required this.adapters,
    DirectoryIdentityLookup? identityLookup,
    this.directoryGrants,
    this.localCovers,
  }) : identityLookup = identityLookup ?? directoryIdentity,
       _explicitIdentityLookup = identityLookup != null;

  /// Bounded lookup using the platform's stored file-path comparison rule.
  Future<String?> indexedVideoFileId(
    String sourceId,
    String relativePath,
  ) async {
    final row = await database
        .customSelect(
          "SELECT local_id FROM media WHERE source_id=? AND local_id=? ${caseInsensitiveFilePaths ? 'COLLATE NOCASE' : ''} AND is_series=0 AND type NOT IN ('music','photo')",
          variables: [Variable(sourceId), Variable(relativePath)],
        )
        .getSingleOrNull();
    return row?.read<String>('local_id');
  }

  final LibraryDatabase database;
  final LocalVideoCoverGenerator? localCovers;
  final Map<MediaSourceKind, SourceAdapter> adapters;
  final DirectoryIdentityLookup identityLookup;
  final MacosDirectoryGrants? directoryGrants;
  final bool _explicitIdentityLookup;
  bool _indexMaintenance = false;
  Completer<void>? _maintenanceDone;
  final _changes = StreamController<void>.broadcast();
  int _contentRevision = 0;
  int _globalContentRevision = 0;
  int _configurationRevision = 0;
  final _sourceContentRevisions = <String, int>{};
  int get globalContentRevision => _globalContentRevision;
  int get configurationRevision => _configurationRevision;
  (int, int) sourceContentRevision(String id) =>
      (_globalContentRevision, _sourceContentRevisions[id] ?? 0);
  (int, int, int) sourceViewRevision(String id) => (
    _globalContentRevision,
    _sourceContentRevisions[id] ?? 0,
    libraryPreferenceRevision(id),
  );
  final _libraryPreferenceRevisions = <String, int>{};
  int get contentRevision => _contentRevision;
  int libraryPreferenceRevision(String sourceId) =>
      _libraryPreferenceRevisions[sourceId] ?? 0;
  final _scans = <String, ScanCancellation>{};
  final _pendingScans = <Future<SourceScanSummary>>{};
  bool _closed = false;
  Stream<void> get changes => _changes.stream;
  bool isScanning(String id) => _scans.containsKey(id);

  SourceAdapter _adapter(MediaSourceKind kind) =>
      adapters[kind] ?? (throw SourceFailure('${kind.label} 尚未接入。'));

  String _locationKey(String location) =>
      location.startsWith('ftp://') || location.startsWith('ftps://')
      ? location
      : pathIdentity(location);

  void _changed({Iterable<String>? sourceIds, bool configuration = true}) {
    if (_closed) return;
    _contentRevision++;
    if (configuration) _configurationRevision++;
    if (sourceIds == null) {
      // Unclassified external mutations retain conservative invalidation.
      _globalContentRevision++;
    } else {
      for (final id in sourceIds.toSet()) {
        _sourceContentRevisions[id] = (_sourceContentRevisions[id] ?? 0) + 1;
      }
    }
    _changes.add(null);
  }

  /// Keep legacy listeners notified; scoped consumers can reuse unrelated
  /// sources and metadata for preference-only transactions.
  void libraryPreferencesChanged(Iterable<String> sourceIds) {
    if (_closed) return;
    for (final id in sourceIds.toSet()) {
      _libraryPreferenceRevisions[id] = libraryPreferenceRevision(id) + 1;
    }
    _changes.add(null);
  }

  /// Publish connector-owned trace mutations through the same browse refresh.
  void traceChanged({Iterable<String>? sourceIds}) =>
      _changed(sourceIds: sourceIds, configuration: sourceIds == null);

  void configurationChanged(Iterable<String> sourceIds) =>
      _changed(sourceIds: sourceIds);

  /// Module-owned writers share the same maintenance/shutdown mutation gate.
  void requireMutationAllowed(String id) {
    if (_closed) throw const SourceFailure('媒体库已关闭。');
    _requireIdle(id);
  }

  Future<void> setRemoteFavorite(MediaIdentity identity, bool favorite) async {
    final item = await media(identity);
    if (item.remote == null) throw const SourceFailure('此媒体没有远程状态。');
    await database.customStatement(
      'UPDATE remote_media_metadata SET value = ? WHERE source_id = ? AND local_id = ?',
      [
        jsonEncode({...item.remote!.toJson(), 'favorite': favorite}),
        identity.sourceId,
        identity.localId,
      ],
    );
    _changed(sourceIds: [identity.sourceId], configuration: false);
  }

  Future<List<MediaSource>> sources({bool includeCounts = true}) =>
      _sources(includeCounts: includeCounts);

  Future<List<MediaSource>> _sources({
    String? id,
    bool includeCounts = true,
  }) async {
    final rows = await database
        .customSelect(
          includeCounts
              ? '''
      SELECT s.*, COUNT(m.local_id) AS item_count,
        COALESCE(SUM(CASE WHEN m.is_series = 0 THEN m.missing ELSE 0 END), 0) AS missing_count
      FROM sources s LEFT JOIN media m ON m.source_id = s.id
        AND (m.is_series = 0 OR s.kind IN ('emby','jellyfin','plex'))
      ${id == null ? '' : 'WHERE s.id = ?'}
      GROUP BY s.id ORDER BY s.name COLLATE NOCASE, s.id
    '''
              : '''SELECT s.*, 0 AS item_count, 0 AS missing_count FROM sources s
                   ${id == null ? '' : 'WHERE s.id = ?'}
                   ORDER BY s.name COLLATE NOCASE, s.id''',
          variables: [if (id != null) Variable(id)],
        )
        .get();
    final result = rows
        .map(
          (r) => MediaSource(
            id: r.read<String>('id'),
            kind: MediaSourceKind.values.byName(r.read<String>('kind')),
            name: r.read<String>('name'),
            location: r.read<String>('location'),
            accessIdentity: r.readNullable<String>('access_identity'),
            recursive: r.read<int>('recursive') != 0,
            ignoreHidden: r.read<int>('ignore_hidden') != 0,
            mediaType: SourceMediaType.fromStorage(
              r.read<String>('media_type'),
            ),
            minimumFileSize: r.read<int>('minimum_file_size'),
            options: SourceOptions.fromJson(
              jsonDecode(r.read<String>('options')) as Map<String, dynamic>,
            ),
            createdAt: _date(r.read<int>('created_at')),
            updatedAt: _date(r.read<int>('updated_at')),
            lastScan: r.readNullable<int>('last_scan') == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    r.read<int>('last_scan'),
                    isUtc: true,
                  ),
            itemCount: r.read<int>('item_count'),
            missingCount: r.read<int>('missing_count'),
          ),
        )
        .toList();
    // Transactional inventory and cleanup snapshots must not wait on mounts.
    if (directoryGrants != null && !database.inTransaction) {
      await directoryGrants!.restore(result);
    }
    return result;
  }

  /// Internal connection/scope checks can skip expensive library counts. UI
  /// callers retain exact counts by default; configuration is always read live.
  Future<MediaSource> source(String id, {bool includeCounts = true}) async {
    final matches = await _sources(id: id, includeCounts: includeCounts);
    if (matches.isEmpty) throw const SourceFailure('该媒体源已移除。');
    return matches.first;
  }

  /// Consistent database snapshot. Filesystem probing happens after this read
  /// transaction, so slow NAS I/O never holds the database transaction open.
  Future<LibraryInventory> inventory() => database.transaction(() async {
    final sourceList = await sources();
    final rows = await database.customSelect('''SELECT media.*, (SELECT value FROM remote_media_metadata r WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata, media_activity.updated_at AS activity_updated_at
             FROM media LEFT JOIN media_activity USING(source_id, local_id)
             ORDER BY title COLLATE NOCASE, source_id, local_id''').get();
    return (
      sources: List<MediaSource>.unmodifiable(sourceList),
      items: List<IndexedMedia>.unmodifiable(rows.map(_media)),
    );
  });

  /// Only load local, top-level rows that could match the displayed group.
  /// The maintenance caller reads this in the same transaction as deletion.
  Future<LibraryInventory> localDuplicateInventory(IndexedMedia item) async {
    final sourceList = await sources(includeCounts: false);
    final rows = await database
        .customSelect(
          '''
      SELECT media.* FROM media
      WHERE source_id IN (SELECT value FROM json_each(?))
        AND parent_id IS NULL AND type = ? AND year IS ?
      ''',
          variables: [
            Variable(
              jsonEncode([
                for (final source in sourceList)
                  if (source.kind.isFileSource) source.id,
              ]),
            ),
            Variable(item.type),
            Variable<int>(item.year),
          ],
        )
        .get();
    return (sources: sourceList, items: rows.map(_media).toList());
  }

  DateTime _date(int milliseconds) =>
      DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);

  Future<bool> isReachable(MediaSource source) async {
    if (source.kind == MediaSourceKind.url) return true;
    if (source.kind == MediaSourceKind.ftp) {
      final adapter = adapters[source.kind];
      return adapter is FtpSourceAdapter &&
          await adapter.isSourceReachable(source);
    }
    if (!source.kind.isFileSource) {
      return false; // Remote reachability is owned by its connection service.
    }
    if (_usesGrants(source.kind)) {
      return await isSafeDirectory(source) &&
          await _adapter(source.kind).isReachable(source.location);
    }
    if (!await _adapter(source.kind).isReachable(source.location)) return false;
    return !_tracksIdentity(source.kind) || await isSafeDirectory(source);
  }

  bool _usesGrants(MediaSourceKind kind) =>
      directoryGrants != null && MacosDirectoryGrants.appliesTo(kind);

  Future<bool> isSafeDirectory(MediaSource source) async {
    if (_usesGrants(source.kind)) return directoryGrants!.isCurrent(source);
    return source.accessIdentity != null &&
        await _directoryIdentity(source.kind, source.location) ==
            source.accessIdentity;
  }

  Future<void> _saveDirectory(
    MediaSourceKind kind,
    String id,
    String root,
    Future<void> Function(String? identity) save,
  ) async {
    if (!_usesGrants(kind)) {
      final identity = _tracksIdentity(kind)
          ? await _directoryIdentity(kind, root)
          : null;
      if (kind == MediaSourceKind.networkDevice && identity == null) {
        throw const SourceFailure('无法确认共享目录的卷标识，请检查共享状态和读取权限。');
      }
      return save(identity);
    }
    final grants = directoryGrants!;
    final identity = await grants.create(id, root, _newId());
    try {
      if (_closed) throw const SourceFailure('媒体库已关闭。');
      await save(identity);
    } catch (_) {
      await grants.forget(id, root, identity);
      rethrow;
    }
  }

  Future<void> _forgetDirectory(MediaSource? source) async {
    if (source == null || !_usesGrants(source.kind)) return;
    final identity = source.accessIdentity;
    if (identity != null) {
      await directoryGrants!.forget(source.id, source.location, identity);
    }
  }

  Future<String?> _directoryIdentity(MediaSourceKind kind, String path) =>
      kind == MediaSourceKind.networkDevice && !_explicitIdentityLookup
      ? windowsSmbDirectoryIdentity(path)
      : identityLookup(path);

  bool _tracksIdentity(MediaSourceKind kind) =>
      kind.isFileSource &&
      (_usesGrants(kind) ||
          _explicitIdentityLookup ||
          _adapter(kind) is FileSourceAdapter);

  void _requireNoMaintenance() {
    if (_indexMaintenance) throw const SourceFailure('正在清理索引，请稍后再试。');
  }

  Future<MediaSource> add({
    String? sourceId,
    required MediaSourceKind kind,
    required String name,
    required String location,
    bool recursive = true,
    bool ignoreHidden = true,
    SourceMediaType mediaType = SourceMediaType.auto,
    int? minimumFileSize,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    _requireNoMaintenance();
    final minimumBytes = minimumFileSize ?? mediaType.newSourceMinimumFileSize;
    if (minimumBytes < 0) {
      throw const SourceFailure('最小文件大小不能为负数。');
    }
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw const SourceFailure('请输入来源名称。');
    }
    final validated = kind.isRemoteVideoSource
        ? _mediaServerLocation(location, kind)
        : await _adapter(kind).validateLocation(location);
    final root = kind == MediaSourceKind.networkDevice
        ? _validateNetworkLocation(location, validated)
        : validated;
    final id = sourceId ?? _newId();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _saveDirectory(
      kind,
      id,
      root,
      (identity) => database.transaction(() async {
        _requireNoMaintenance();
        await _checkDuplicate(root);
        await database.customStatement(
          '''
        INSERT INTO sources(id, kind, name, location, location_key, recursive, ignore_hidden,
          media_type, minimum_file_size, options, created_at, updated_at, access_identity)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
          [
            id,
            kind.name,
            normalizedName,
            root,
            _locationKey(root),
            recursive ? 1 : 0,
            ignoreHidden ? 1 : 0,
            mediaType.storageValue,
            minimumBytes,
            jsonEncode(options.toJson()),
            now,
            now,
            identity,
          ],
        );
      }),
    );
    _changed(sourceIds: [id]);
    return source(id);
  }

  /// AppState.addSources: skip existing directories, name from the directory,
  /// save in selection order, then let the controller enqueue only new sources.
  Future<FolderAddResult> addFolders({
    required List<String> locations,
    SourceMediaType mediaType = SourceMediaType.auto,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    // SourcesView.submitConfiguredSource: these categories never fetch metadata.
    // Keep the wizard's other policies and existing caller defaults unchanged.
    final metadata =
        mediaType != SourceMediaType.photo &&
        mediaType != SourceMediaType.homeVideo &&
        options.includeInMetadataFetch;
    final normalizedOptions = SourceOptions.fromJson({
      ...options.toJson(),
      'includeInMetadataFetch': metadata,
      'preferMetadataWriteToSource':
          metadata && options.preferMetadataWriteToSource,
    });
    final existing = (await sources())
        .map((s) => _locationKey(s.location))
        .toSet();
    final saved = <MediaSource>[];
    final skipped = <String>[];
    final failures = <FolderAddFailure>[];
    for (final location in locations) {
      // A disconnected directory that is already in the library is still a
      // duplicate; don't require a new access grant just to skip it.
      if (existing.contains(_locationKey(p.normalize(location)))) {
        skipped.add(location);
        continue;
      }
      try {
        final root = await _adapter(MediaSourceKind.localFolder)
            .validateLocation(location);
        if (existing.contains(_locationKey(root))) {
          skipped.add(location);
          continue;
        }
        final created = await add(
          kind: MediaSourceKind.localFolder,
          name: p.basename(location).isEmpty ? location : p.basename(location),
          location: root,
          mediaType: mediaType,
          options: normalizedOptions,
        );
        saved.add(created);
        // Failed saves must remain retryable within this batch and later ones.
        existing.add(_locationKey(root));
      } on Exception catch (error) {
        failures.add((location: location, error: error));
      }
    }
    if (saved.isEmpty && failures.isEmpty && locations.isNotEmpty) {
      final private = mediaType == SourceMediaType.privateCollection;
      throw SourceFailure(
        private
            ? (locations.length == 1 ? '该保险库媒体源已添加。' : '所选保险库媒体源均已添加。')
            : (locations.length == 1
                  ? '目录「${p.basename(locations.single).isEmpty ? locations.single : p.basename(locations.single)}」已添加为媒体源。'
                  : '所选目录均已添加为媒体源。'),
      );
    }
    return FolderAddResult(
      added: saved,
      skippedLocations: skipped,
      failures: failures,
    );
  }

  /// Storage operation. SourceScans coordinates AppState's save/restart sequence.
  /// Configuration can be saved during a scan: that scan keeps its immutable
  /// source snapshot until the controller cancels it after a successful save.
  Future<MediaSource> updateSettings(
    String id, {
    String? name,
    bool? recursive,
    bool? ignoreHidden,
    SourceMediaType? mediaType,
    int? minimumFileSize,
    SourceOptions? options,
    bool allowDuringScan = false,
  }) async {
    _requireNoMaintenance();
    if (!allowDuringScan) _requireIdle(id);
    await database.transaction(() async {
      _requireNoMaintenance();
      if (!allowDuringScan) _requireIdle(id);
      final current = await source(id);
      final title = (name ?? current.name).trim();
      if (title.isEmpty) {
        throw const SourceFailure('请输入来源名称。');
      }
      final type = mediaType ?? current.mediaType;
      var minimum = minimumFileSize ?? current.minimumFileSize;
      if (minimum < 0) throw const SourceFailure('最小文件大小不能为负数。');
      // AppState.updateSource uses a strict > 5 MiB adjustment for music.
      if (type == SourceMediaType.music && minimum > 5 * 1024 * 1024) {
        minimum = 512 * 1024;
      }
      var nextOptions = options ?? current.options;
      if (current.kind == MediaSourceKind.url) {
        nextOptions = SourceOptions.fromJson({
          ...nextOptions.toJson(),
          'autoScan': false,
          'includeInMetadataFetch': false,
          'preferMetadataWriteToSource': false,
        });
      }
      final previousLibraries = current.options.selectedEmbyLibraryIDs.toSet();
      final nextLibraries = nextOptions.selectedEmbyLibraryIDs.toSet();
      // An empty selection means all libraries. A completed narrower snapshot
      // cannot certify newly selected libraries, even if their next sync fails.
      // Invalidate in the settings transaction; keep media and playback intact.
      final expandsEmbyScope =
          current.kind.isRemoteVideoSource &&
          previousLibraries.isNotEmpty &&
          (nextLibraries.isEmpty ||
              !previousLibraries.containsAll(nextLibraries));
      await database.customStatement(
        '''
        UPDATE sources SET name = ?, recursive = ?, ignore_hidden = ?,
          media_type = ?, minimum_file_size = ?, options = ?,
          last_scan = CASE WHEN ? = 1 THEN NULL ELSE last_scan END,
          updated_at = ? WHERE id = ?
      ''',
        [
          title,
          (recursive ?? current.recursive) ? 1 : 0,
          (ignoreHidden ?? current.ignoreHidden) ? 1 : 0,
          type.storageValue,
          minimum,
          jsonEncode(nextOptions.toJson()),
          expandsEmbyScope ? 1 : 0,
          DateTime.now().toUtc().millisecondsSinceEpoch,
          id,
        ],
      );
    });
    _changed(sourceIds: [id]);
    return source(id);
  }

  Future<void> _checkDuplicate(String root, {String? except}) async {
    final rows = await database
        .customSelect(
          'SELECT id FROM sources WHERE location_key = ?',
          variables: [Variable(_locationKey(root))],
        )
        .get();
    if (rows.any((r) => r.read<String>('id') != except)) {
      throw const SourceFailure('此目录已经添加为媒体源。');
    }
  }

  void _requireIdle(String id) {
    _requireNoMaintenance();
    if (_scans.containsKey(id)) {
      throw const SourceFailure('请先取消扫描并等待结束。');
    }
  }

  String _validateNetworkLocation(String selected, String resolved) {
    final expected = SmbLocation.fromDirectory(selected);
    final actual = SmbLocation.fromDirectory(resolved);
    if (!expected.sameDirectory(actual)) {
      throw const SourceFailure('所选 SMB 目录实际指向其他位置，请选择共享中的真实目录。');
    }
    return actual.directory;
  }

  Future<void> relocate(String id, String location) async {
    _requireIdle(id);
    final existing = await source(id);
    if (existing.kind == MediaSourceKind.ftp) {
      throw const SourceFailure('FTP 来源的连接地址需要重新添加。');
    }
    if (existing.kind == MediaSourceKind.networkDevice) {
      throw const SourceFailure('请从媒体源的「重新挂载」恢复 SMB 连接。');
    }
    final root = await _adapter(existing.kind).validateLocation(location);
    await _saveDirectory(
      existing.kind,
      id,
      root,
      (identity) => database.transaction(() async {
        _requireIdle(id);
        if (_usesGrants(existing.kind)) {
          final current = (await _sources(
            id: id,
            includeCounts: false,
          )).firstOrNull;
          if (current == null ||
              current.location != existing.location ||
              current.accessIdentity != existing.accessIdentity) {
            throw const SourceFailure('媒体源位置已改变，请重新选择目录。');
          }
        }
        await _checkDuplicate(root, except: id);
        await database.customStatement(
          'UPDATE sources SET location = ?, location_key = ?, access_identity = ?, last_scan = NULL, updated_at = ? WHERE id = ?',
          [
            root,
            _locationKey(root),
            identity,
            DateTime.now().toUtc().millisecondsSinceEpoch,
            id,
          ],
        );
      }),
    );
    await _forgetDirectory(existing);
    _changed(sourceIds: [id]);
  }

  /// Removes this application's index only, never files in the selected folder.
  Future<void> remove(String id) async {
    _requireIdle(id);
    MediaSource? removed;
    await database.transaction(() async {
      _requireIdle(id);
      if (directoryGrants != null) {
        removed = (await _sources(id: id, includeCounts: false)).firstOrNull;
      }
      await database.customStatement('DELETE FROM sources WHERE id = ?', [id]);
    });
    await _forgetDirectory(removed);
    _changed(sourceIds: [id]);
  }

  /// Validation runs outside SQL transactions. Gate mutations/scans until the
  /// fresh filesystem checks and atomic index commit finish.
  Future<({int removed, int retained})> removeRevalidatedMissing(
    Set<MediaIdentity> requested,
    Future<Set<MediaIdentity>> Function(LibraryInventory) revalidate,
  ) async {
    if (_closed) throw const SourceFailure('媒体库已关闭。');
    _requireNoMaintenance();
    if (_scans.isNotEmpty) throw const SourceFailure('请先取消扫描并等待结束。');
    if (requested.isEmpty) return (removed: 0, retained: 0);
    _indexMaintenance = true;
    final done = _maintenanceDone = Completer<void>();
    try {
      final before = await database.transaction(
        () async => (
          inventory: await inventory(),
          fingerprint: await _cleanupFingerprint(requested),
        ),
      );
      await directoryGrants?.restore(before.inventory.sources);
      final safe = (await revalidate(before.inventory)).intersection(requested);
      if (safe.isEmpty) return (removed: 0, retained: requested.length);
      var removed = 0;
      await database.transaction(() async {
        if (_closed ||
            await _cleanupFingerprint(requested) != before.fingerprint) {
          throw const SourceFailure('媒体库状态已变化，请重新检测后再清理。');
        }
        final parents = <MediaIdentity>{};
        for (final item in before.inventory.items) {
          if (!safe.contains(item.identity) || item.isSeries) continue;
          removed += await database.customUpdate(
            'DELETE FROM media WHERE source_id = ? AND local_id = ? AND is_series = 0',
            variables: [
              Variable(item.identity.sourceId),
              Variable(item.identity.localId),
            ],
          );
          if (item.parentId != null) {
            parents.add((
              sourceId: item.identity.sourceId,
              localId: item.parentId!,
            ));
          }
        }
        for (final parent in parents) {
          await database.customStatement(
            '''
            DELETE FROM media WHERE source_id = ? AND local_id = ? AND is_series = 1
              AND NOT EXISTS (SELECT 1 FROM media child
                WHERE child.source_id = media.source_id AND child.parent_id = media.local_id)
          ''',
            [parent.sourceId, parent.localId],
          );
        }
      });
      if (removed > 0) {
        _changed(
          sourceIds: requested.map((id) => id.sourceId),
          configuration: false,
        );
      }
      return (removed: removed, retained: requested.length - removed);
    } finally {
      _indexMaintenance = false;
      _maintenanceDone = null;
      done.complete();
    }
  }

  /// Index-only removal, gated against scans/other maintenance. Children are
  /// removed before parents; no filesystem or remote deletion occurs here.
  /// Revalidation reads the selected rows in the same deletion transaction.
  Future<int> removeIndexedItems(
    Set<MediaIdentity> requested, {
    Future<void> Function(List<IndexedMedia>)? revalidate,
  }) async {
    if (_closed) throw const SourceFailure('媒体库已关闭。');
    _requireNoMaintenance();
    if (_scans.isNotEmpty) throw const SourceFailure('请先取消扫描并等待结束。');
    if (requested.isEmpty) return 0;
    final grouped = <String, List<String>>{};
    for (final id in requested) {
      grouped.putIfAbsent(id.sourceId, () => []).add(id.localId);
    }
    _indexMaintenance = true;
    final done = _maintenanceDone = Completer<void>();
    try {
      final (removed, removedContainers) = await database.transaction(() async {
        final selected = [
          for (final entry in grouped.entries)
            ...await indexedSelection(
              entry.key,
              entry.value,
              descendants: true,
            ),
        ];
        final byId = {for (final item in selected) item.identity: item};
        if (requested.any((id) => !byId.containsKey(id))) {
          throw const SourceFailure('部分内容已移除，请刷新后重试。');
        }
        if (revalidate != null) await revalidate(selected);
        final children = <MediaIdentity, List<IndexedMedia>>{};
        for (final item in selected) {
          if (item.parentId != null) {
            (children[(
                      sourceId: item.identity.sourceId,
                      localId: item.parentId!,
                    )] ??=
                    [])
                .add(item);
          }
        }
        final ordered = <MediaIdentity>[];
        final visited = <MediaIdentity>{};
        void visit(MediaIdentity id) {
          if (!visited.add(id)) return;
          for (final child in children[id] ?? <IndexedMedia>[]) {
            visit(child.identity);
          }
          ordered.add(id);
        }

        for (final id in requested) {
          visit(id);
        }
        await PlaybackRepository(database)
            .clearHistory(ordered, publishTrakt: false);
        var count = 0;
        for (final id in ordered) {
          count += await database.customUpdate(
            'DELETE FROM media WHERE source_id=? AND local_id=?',
            variables: [Variable(id.sourceId), Variable(id.localId)],
          );
        }
        final containers = await database.customUpdate(
          '''
          DELETE FROM sources WHERE kind = 'url'
            AND id IN (SELECT value FROM json_each(?))
            AND NOT EXISTS (SELECT 1 FROM media WHERE source_id = sources.id)
        ''',
          variables: [Variable(jsonEncode(grouped.keys.toList()))],
        );
        return (count, containers);
      });
      if (removed > 0) {
        _changed(sourceIds: grouped.keys, configuration: removedContainers > 0);
      }
      return removed;
    } finally {
      _indexMaintenance = false;
      _maintenanceDone = null;
      done.complete();
    }
  }

  Future<String> _cleanupFingerprint(Set<MediaIdentity> requested) async {
    final sources = await database
        .customSelect('SELECT * FROM sources ORDER BY id')
        .get();
    final ids = requested.toList()
      ..sort((a, b) {
        final source = a.sourceId.compareTo(b.sourceId);
        return source == 0 ? a.localId.compareTo(b.localId) : source;
      });
    final records = <Map<String, Object?>>[];
    for (var offset = 0; offset < ids.length; offset += 200) {
      final chunk = ids.skip(offset).take(200).toList();
      final rows = await database
          .customSelect(
            'SELECT media.*, (SELECT value FROM remote_media_metadata r WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata FROM media WHERE (source_id, local_id) IN '
            '(${List.filled(chunk.length, '(?, ?)').join(',')}) ORDER BY source_id, local_id',
            variables: chunk
                .expand((id) => [Variable(id.sourceId), Variable(id.localId)])
                .toList(),
          )
          .get();
      records.addAll(rows.map((row) => row.data));
    }
    return jsonEncode([sources.map((row) => row.data).toList(), records]);
  }

  Future<IndexedMediaPage> browse(
    String id, {
    int offset = 0,
    int limit = 60,
    bool topLevelOnly = false,
  }) async {
    if (offset < 0 || limit < 1 || limit > 200) {
      throw ArgumentError('Invalid page');
    }
    return database.transaction(() async {
      final total = await database
          .customSelect(
            'SELECT COUNT(*) AS n FROM media WHERE source_id = ? AND ${topLevelOnly ? 'parent_id IS NULL' : 'is_series = 0'}',
            variables: [Variable(id)],
          )
          .getSingle();
      final rows = await database
          .customSelect(
            '''
        SELECT media.*, (SELECT value FROM remote_media_metadata r WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata FROM media WHERE source_id = ? AND ${topLevelOnly ? 'parent_id IS NULL' : 'is_series = 0'}
        ORDER BY title COLLATE NOCASE, local_id LIMIT ? OFFSET ?
      ''',
            variables: [Variable(id), Variable(limit), Variable(offset)],
          )
          .get();
      return IndexedMediaPage(
        items: rows.map(_media).toList(),
        total: total.read<int>('n'),
      );
    });
  }

  Future<List<IndexedMedia>> indexedSource(String id) =>
      _indexedWhere('media.source_id = ?', [Variable(id)]);

  /// Query only the selected identities. json_each avoids SQLite's bound
  /// parameter limit on large selections; UNION also terminates parent cycles.
  Future<List<IndexedMedia>> indexedSelection(
    String sourceId,
    Iterable<String> localIds, {
    bool descendants = false,
  }) {
    final ids = localIds.toSet();
    if (ids.isEmpty) return Future.value([]);
    return _indexedWhere(
      'media.source_id = ? AND media.local_id = chosen.local_id',
      [
        Variable(jsonEncode(ids.toList())),
        if (descendants) Variable(sourceId),
        Variable(sourceId),
      ],
      prefix:
          '''WITH RECURSIVE chosen(local_id) AS (
        SELECT value FROM json_each(?)
        ${descendants ? '''UNION
          SELECT child.local_id FROM media child INDEXED BY media_parent JOIN chosen parent
            ON child.parent_id = parent.local_id WHERE child.source_id = ?''' : ''}
      )''',
      // CROSS JOIN keeps selected IDs outermost. Otherwise SQLite can prefer
      // the title-order index and walk the entire source for a single ID.
      from: 'chosen CROSS JOIN media',
    );
  }

  Future<List<IndexedMedia>> indexedChildren(MediaIdentity parent) =>
      _indexedWhere('media.source_id = ? AND media.parent_id = ?', [
        Variable(parent.sourceId),
        Variable(parent.localId),
      ], from: 'media INDEXED BY media_parent');

  /// Read only queue candidates, not every episode's remote JSON in the
  /// library. Keep the original inventory order for equal sort keys.
  Future<List<IndexedMedia>> playbackQueueCandidates(
    IndexedMedia current,
  ) => database.transaction(() async {
    final parentId = current.parentId;
    if (parentId != null) {
      final parents = await indexedSelection(current.identity.sourceId, [
        parentId,
      ]);
      if (parents.isNotEmpty && parents.single.isSeries) {
        return [
          parents.single,
          ...await _indexedWhere(
            'media.source_id = ? AND media.parent_id = ? AND media.is_series = 0',
            [Variable(current.identity.sourceId), Variable(parentId)],
            from: 'media INDEXED BY media_parent',
          ),
        ];
      }
    }
    // Root videos span all sources. Iterate sources first to use the
    // (source_id, parent_id) index rather than walking all episodes.
    return _indexedWhere(
      "media.source_id = queue_sources.id AND media.parent_id IS NULL AND media.is_series = 0 AND media.type NOT IN ('music', 'photo')",
      [],
      from: 'sources queue_sources CROSS JOIN media INDEXED BY media_parent',
      orderBy: 'media.title COLLATE NOCASE, media.source_id, media.local_id',
    );
  });

  Future<List<IndexedMedia>> _indexedWhere(
    String where,
    List<Variable> variables, {
    String prefix = '',
    String from = 'media',
    String orderBy = 'media.title COLLATE NOCASE, media.local_id',
  }) async {
    final rows = await database.customSelect(
      '''$prefix SELECT media.*, r.value AS remote_metadata,
        a.updated_at AS activity_updated_at
        FROM $from LEFT JOIN remote_media_metadata r ON r.source_id = media.source_id AND r.local_id = media.local_id
        LEFT JOIN media_activity a ON a.source_id = media.source_id AND a.local_id = media.local_id
        WHERE $where ORDER BY $orderBy''',
      variables: variables,
    ).get();
    final data = rows.map((r) => r.data).toList();
    return data.length > 180
        ? _decodeIndexedRowsInBackground(data)
        : data.map(_indexedMediaFromSql).toList();
  }

  IndexedMedia _media(QueryRow row) => _indexedMediaFromSql(row.data);

  /// Shared decoding for immutable SQL snapshots after their read transaction.
  static IndexedMedia decodeIndexedRow(Map<String, dynamic> row) =>
      _indexedMediaFromSql(row);

  Future<bool> isVaultMedia(MediaIdentity identity) async {
    final row = await database
        .customSelect(
          '''
      WITH RECURSIVE ancestry(id, type, parent_id) AS (
        SELECT local_id, type, parent_id FROM media WHERE source_id=? AND local_id=?
        UNION
        SELECT m.local_id, m.type, m.parent_id FROM media m
        JOIN ancestry a ON a.parent_id=m.local_id WHERE m.source_id=?
      )
      SELECT EXISTS(SELECT 1 FROM sources WHERE id=? AND media_type IN ('private','privateCollection'))
        OR EXISTS(SELECT 1 FROM ancestry WHERE type IN ('private','privateCollection')) AS hidden
      ''',
          variables: [
            Variable(identity.sourceId),
            Variable(identity.localId),
            Variable(identity.sourceId),
            Variable(identity.sourceId),
          ],
        )
        .getSingle();
    return row.read<int>('hidden') != 0;
  }

  Future<IndexedMedia> media(MediaIdentity identity) async {
    final row = await database
        .customSelect(
          'SELECT media.*, (SELECT value FROM remote_media_metadata r WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata FROM media WHERE source_id = ? AND local_id = ?',
          variables: [Variable(identity.sourceId), Variable(identity.localId)],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('该媒体已移除或尚未入库。');
    return _media(row);
  }

  /// Top-level movies for one source. Used by iOS work grouping for split
  /// movies (CD1/CD2/Pt1/Pt2) without scanning episodes.
  Future<List<IndexedMedia>> topLevelMovies(String sourceId) async {
    final rows = await database
        .customSelect(
          '''SELECT media.*, (SELECT value FROM remote_media_metadata r
             WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata
             FROM media WHERE source_id = ? AND parent_id IS NULL AND type = 'movie' ''',
          variables: [Variable(sourceId)],
        )
        .get();
    return rows.map(_media).toList(growable: false);
  }

  Future<List<IndexedSeason>> seasons(MediaIdentity series) async {
    final parent = await media(series);
    if (!parent.isSeries) return [];
    final rows = await database
        .customSelect(
          '''
      SELECT season_number, COUNT(*) AS count FROM media
      WHERE source_id = ? AND parent_id = ?
      GROUP BY season_number ORDER BY season_number IS NULL, season_number
    ''',
          variables: [Variable(series.sourceId), Variable(series.localId)],
        )
        .get();
    return rows
        .map(
          (row) => IndexedSeason(
            number: row.readNullable<int>('season_number'),
            episodeCount: row.read<int>('count'),
          ),
        )
        .toList();
  }

  Future<IndexedMediaPage> episodes(
    MediaIdentity series, {
    required int? seasonNumber,
    int offset = 0,
    int limit = 60,
  }) async {
    if (offset < 0 || limit < 1 || limit > 200) {
      throw ArgumentError('Invalid page');
    }
    await media(series);
    return database.transaction(() async {
      final where = 'source_id = ? AND parent_id = ? AND season_number IS ?';
      final bindings = <Variable>[
        Variable(series.sourceId),
        Variable(series.localId),
        Variable<int>(seasonNumber),
      ];
      final total = await database
          .customSelect(
            'SELECT COUNT(*) AS n FROM media WHERE $where',
            variables: bindings,
          )
          .getSingle();
      final rows = await database
          .customSelect(
            '''
        SELECT media.*, (SELECT value FROM remote_media_metadata r WHERE r.source_id = media.source_id AND r.local_id = media.local_id) AS remote_metadata FROM media WHERE $where
        ORDER BY episode_number ASC, title COLLATE NOCASE ASC, local_id ASC LIMIT ? OFFSET ?
      ''',
            variables: [...bindings, Variable(limit), Variable(offset)],
          )
          .get();
      return IndexedMediaPage(
        items: rows.map(_media).toList(),
        total: total.read<int>('n'),
      );
    });
  }

  void cancel(String id) => _scans[id]?.cancel();

  Future<SourceScanSummary> scan(
    String id, {
    void Function(SourceScanProgress progress)? onProgress,
    Set<String>? changedPaths,
  }) {
    _requireIdle(id);
    if (_closed) throw const SourceFailure('媒体库已关闭。');
    final token = ScanCancellation();
    _scans[id] = token;
    final work = _scan(id, token, onProgress, changedPaths);
    _pendingScans.add(work);
    return work.whenComplete(() {
      _pendingScans.remove(work);
      _scans.remove(id);
    });
  }

  /// Foreground pages are additive cache entries, never a completed snapshot.
  /// Existing rows (including local trace and manual preferences) stay untouched.
  Future<void> cacheRemoteItems(
    MediaSource expected,
    List<IndexedMedia> items, {
    required ScanCancellation cancellation,
    bool fillMusicTrackNumbers = false,
  }) async {
    cancellation.check();
    if (_closed || _indexMaintenance) {
      throw const SourceFailure('媒体库正在关闭或维护，请稍后重试。');
    }
    var added = false;
    await database.transaction(() async {
      final current = await source(expected.id, includeCounts: false);
      if (!current.kind.isRemoteVideoSource ||
          current.kind != expected.kind ||
          current.location != expected.location ||
          jsonEncode(current.options.toJson()) !=
              jsonEncode(expected.options.toJson()) ||
          items.any(
            (i) => i.identity.sourceId != current.id || i.remote == null,
          )) {
        throw const SourceFailure('媒体库范围已改变，请重新打开。');
      }
      // Check inside the same transaction as the insert: a completed snapshot
      // may have pruned items while this foreground HTTP page was in flight.
      if (current.lastScan != expected.lastScan) {
        throw const SourceFailure('媒体库已重新同步，请刷新后重试。');
      }
      final existing = <String>{};
      final withoutTrackNumbers = <String>{};
      // Check only this page's identities, not every row in a large local index.
      for (var start = 0; start < items.length; start += 250) {
        final page = items.skip(start).take(250).toList();
        final placeholders = List.filled(page.length, '?').join(',');
        final rows = await database
            .customSelect(
              fillMusicTrackNumbers
                  ? '''SELECT m.local_id, json_type(r.value, '\$.trackNumber') AS music_track_number_type
                      FROM media m LEFT JOIN remote_media_metadata r USING (source_id, local_id)
                      WHERE m.source_id=? AND m.local_id IN ($placeholders)'''
                  : 'SELECT local_id FROM media WHERE source_id = ? AND local_id IN ($placeholders)',
              variables: [
                Variable(current.id),
                ...page.map((i) => Variable(i.identity.localId)),
              ],
            )
            .get();
        for (final row in rows) {
          final id = row.read<String>('local_id');
          existing.add(id);
          if (fillMusicTrackNumbers &&
              row.readNullable<String>('music_track_number_type') == null) {
            withoutTrackNumbers.add(id);
          }
        }
      }
      if (fillMusicTrackNumbers) {
        // Foreground audio can enrich existing scans without replacing trace,
        // changing membership, or republishing an older whole snapshot.
        for (final item in items) {
          if (item.type != 'music' ||
              !withoutTrackNumbers.remove(item.identity.localId)) {
            continue;
          }
          cancellation.check();
          final changed = await database.customUpdate(
            '''UPDATE remote_media_metadata SET value=json_set(value, '\$.trackNumber', ?)
              WHERE source_id=? AND local_id=? AND json_type(value, '\$.trackNumber') IS NULL
              AND EXISTS (SELECT 1 FROM media m
                WHERE m.source_id=remote_media_metadata.source_id AND
                  m.local_id=remote_media_metadata.local_id AND m.type='music')''',
            variables: [
              Variable<int>(item.remote!.trackNumber),
              Variable(current.id),
              Variable(item.identity.localId),
            ],
          );
          if (changed != 0 && item.posterPath != null) {
            await database.customStatement(
              'UPDATE media SET poster_path=? WHERE source_id=? AND local_id=? AND poster_path IS NULL',
              [item.posterPath, current.id, item.identity.localId],
            );
          }
          added = added || changed != 0;
        }
      }
      final missing = fillMusicTrackNumbers && current.lastScan != null
          ? const <IndexedMedia>[]
          : items.where((i) => existing.add(i.identity.localId)).toList();
      cancellation.check();
      if (missing.isEmpty) return;
      await RemoteIndexWriter(database).write(
        current.id,
        missing,
        importedAt: current.createdAt,
        traceMode: current.options.remoteTraceSyncMode,
        cancellation: cancellation,
      );
      cancellation.check();
      added = true;
    });
    if (added) _changed(sourceIds: [expected.id], configuration: false);
  }

  /// Remote sync is a snapshot transaction, not a filesystem scan. Failed or
  /// cancelled fetches never modify media, progress, or the last successful time.
  Future<SourceScanSummary> syncRemote(
    String id,
    Future<List<IndexedMedia>> Function(MediaSource, ScanCancellation) fetch, {
    void Function(SourceScanProgress)? onProgress,
    Future<void> Function()? commitSnapshot,
  }) {
    _requireIdle(id);
    if (_closed) throw const SourceFailure('媒体库已关闭。');
    final cancellation = ScanCancellation();
    _scans[id] = cancellation;
    final work = _syncRemote(
      id,
      cancellation,
      fetch,
      onProgress,
      commitSnapshot,
    );
    _pendingScans.add(work);
    return work.whenComplete(() {
      _pendingScans.remove(work);
      _scans.remove(id);
    });
  }

  Future<SourceScanSummary> _syncRemote(
    String id,
    ScanCancellation cancellation,
    Future<List<IndexedMedia>> Function(MediaSource, ScanCancellation) fetch,
    void Function(SourceScanProgress)? onProgress,
    Future<void> Function()? commitSnapshot,
  ) async {
    final runId = _newId();
    try {
      final current = await source(id);
      if (!current.kind.isRemoteVideoSource) {
        throw const SourceFailure('此来源不支持远程同步。');
      }
      final snapshot = await fetch(current, cancellation);
      cancellation.check();
      if (snapshot.any(
        (item) => item.identity.sourceId != id || item.remote == null,
      )) {
        throw const SourceFailure('远程媒体来源身份无效，已保留原索引。');
      }
      await database.transaction(() async {
        cancellation.check();
        final latest = await source(id);
        if (latest.kind != current.kind ||
            latest.location != current.location ||
            jsonEncode(latest.options.toJson()) !=
                jsonEncode(current.options.toJson())) {
          throw const SourceFailure('同步期间库范围已改变，请重新同步。');
        }
        await RemoteIndexWriter(database).write(
          id,
          snapshot,
          traceMode: current.options.remoteTraceSyncMode,
          cancellation: cancellation,
          runId: runId,
          onProgress: onProgress,
        );
        await commitSnapshot?.call();
        await database.customStatement(
          'DELETE FROM media WHERE source_id = ? AND local_id NOT IN (SELECT local_id FROM scan_stage WHERE run_id = ?)',
          [id, runId],
        );
        await database.customStatement(
          // last_scan also versions foreground cursors. Advance even if two
          // commits share a millisecond or the system clock has moved back.
          'UPDATE sources SET last_scan = MAX(COALESCE(last_scan + 1, 0), ?) WHERE id = ?',
          [DateTime.now().toUtc().millisecondsSinceEpoch, id],
        );
        cancellation.check();
      });
      onProgress?.call(
        SourceScanProgress(
          totalFiles: snapshot.length,
          processedFiles: snapshot.length,
          importedItems: snapshot.length,
        ),
      );
      return SourceScanSummary(
        scannedFiles: snapshot.length,
        importedItems: snapshot.length,
        skippedFiles: 0,
        errors: const [],
      );
    } finally {
      await database.customStatement(
        'DELETE FROM scan_stage WHERE run_id = ?',
        [runId],
      );
      _changed(sourceIds: [id]);
    }
  }

  Future<SourceScanSummary> _scan(
    String id,
    ScanCancellation token,
    void Function(SourceScanProgress)? progress,
    Set<String>? changedPaths,
  ) async {
    final runId = _newId();
    var total = 0;
    var processed = 0;
    var imported = 0;
    var skipped = 0;
    final errors = <String>[];
    final removed = <String>{};
    try {
      final current = await source(id);
      if (_tracksIdentity(current.kind) && !await isSafeDirectory(current)) {
        throw const SourceFailure('无法确认原媒体来源的挂载状态或读取权限，已保留索引。请恢复挂载或重新定位来源。');
      }
      void publish(String? path) => progress?.call(
        SourceScanProgress(
          totalFiles: total,
          processedFiles: processed,
          importedItems: imported,
          skippedFiles: skipped,
          errors: List.unmodifiable(errors),
          currentPath: current.mediaType == SourceMediaType.privateCollection
              ? null
              : path,
        ),
      );
      final adapter = _adapter(current.kind);
      if (changedPaths != null && adapter is! FileSourceAdapter) {
        throw const SourceFailure('此来源不支持文件增量更新。');
      }
      final events = changedPaths == null
          ? adapter.scan(current, token)
          : (adapter as FileSourceAdapter).scanChanges(
              current,
              token,
              changedPaths,
            );
      final covers = localCovers;
      final settings = covers != null && covers.supports(current)
          ? await covers.readSettings()
          : null;
      final enabled =
          settings != null &&
          settings.mode != LocalCoverMode.none &&
          current.options.screenshotFallbackEnabled;
      final scanned = enabled
          ? covers!.enrich(events, current, settings, token)
          : events.map<LocalCoverScanEvent>(
              (event) => (event: event, cover: null),
            );
      await for (final result in scanned) {
        token.check();
        final event = result.event;
        switch (event) {
          case ScanCatalogued():
            total = event.totalFiles;
            publish(null);
          case ScanFileRemoved():
            removed.add(event.path);
            processed++;
            publish(event.path);
          case ScanFileProcessed():
            var error = event.error;
            if (error == null && event.item != null) {
              try {
                await _import(
                  runId,
                  event.item!,
                  parent: event.parent,
                  sourceType: current.mediaType,
                  generatedCover: result.cover,
                  useEpisodePoster: settings != null,
                  clearGeneratedCover: settings != null && !enabled,
                );
                imported++;
              } catch (_) {
                error = '文件索引写入失败，请检查磁盘空间和数据库。';
              }
            } else if (error == null) {
              skipped++;
            }
            if (error != null) {
              errors.add(
                current.mediaType == SourceMediaType.privateCollection
                    ? '隐私媒体源中有文件扫描失败。'
                    : error,
              );
            }
            processed++;
            publish(event.path);
        }
      }
      token.check();
      // Original MediaScanner commits each import immediately, and prunes
      // missing items only after an uninterrupted run with no file errors.
      if (errors.isEmpty) {
        if (_tracksIdentity(current.kind) && !await isSafeDirectory(current)) {
          throw const SourceFailure('扫描结束时来源状态发生变化，已保留索引。');
        }
        await database.transaction(() async {
          token.check();
          final latest = await source(id, includeCounts: false);
          if (latest.location != current.location ||
              latest.updatedAt != current.updatedAt) {
            throw const SourceFailure('扫描期间来源设置已改变，已保留原索引。');
          }
          if (changedPaths == null) {
            await database.customStatement(
              '''
              DELETE FROM media WHERE source_id = ? AND local_id NOT IN
                (SELECT local_id FROM scan_stage WHERE run_id = ?)
              ''',
              [id, runId],
            );
            await database.customStatement(
              'UPDATE sources SET last_scan = ? WHERE id = ?',
              [DateTime.now().toUtc().millisecondsSinceEpoch, id],
            );
          } else {
            // Never prune unrelated files, or label a partial update a full scan.
            for (final path in removed) {
              token.check();
              final parent = Directory(p.dirname(path));
              if (!p.equals(await parent.resolveSymbolicLinks(), parent.path)) {
                throw const SourceFailure('文件父目录身份已改变，已保留索引。');
              }
              final entries = await Directory(p.dirname(path))
                  .list(followLinks: false)
                  .map((e) => e.path)
                  .toList();
              if (entries.any((entry) => p.equals(entry, path))) continue;
              final relative = p.posix.joinAll(
                p.split(p.relative(path, from: current.location)),
              );
              await database.customStatement(
                'DELETE FROM media WHERE source_id=? AND local_id=? AND is_series=0',
                [id, relative],
              );
            }
            await database.customStatement(
              '''DELETE FROM media WHERE source_id=? AND is_series=1
                AND NOT EXISTS (SELECT 1 FROM media child
                  WHERE child.source_id=media.source_id AND child.parent_id=media.local_id)''',
              [id],
            );
          }
          token.check();
        });
      }
      return SourceScanSummary(
        scannedFiles: total,
        importedItems: imported,
        skippedFiles: skipped,
        errors: errors,
      );
    } finally {
      try {
        await database.customStatement(
          'DELETE FROM scan_stage WHERE run_id = ?',
          [runId],
        );
      } finally {
        // Failed and cancelled runs can contain successfully committed files.
        _changed(sourceIds: [id]);
      }
    }
  }

  Future<void> _import(
    String runId,
    IndexedMedia item, {
    IndexedMedia? parent,
    required SourceMediaType sourceType,
    required String? generatedCover,
    required bool useEpisodePoster,
    required bool clearGeneratedCover,
  }) => database.transaction(() async {
    if (parent != null) {
      if (!parent.isSeries ||
          parent.identity.sourceId != item.identity.sourceId ||
          item.parentId != parent.identity.localId) {
        throw StateError('Invalid series/episode association');
      }
      await _upsert(
        runId,
        parent,
        identityKind: 'show',
        fallbackPoster: useEpisodePoster
            ? item.posterPath ?? generatedCover
            : null,
        clearGeneratedCover: clearGeneratedCover,
      );
    }
    final identityKind = sourceType == SourceMediaType.photo
        ? (item.type == 'photo' ? 'photo' : 'albumvideo')
        : item.type == 'episode'
        ? 'episode'
        : item.type == 'music'
        ? 'music'
        : 'movie';
    await _upsert(
      runId,
      item,
      identityKind: identityKind,
      fallbackPoster: generatedCover,
      clearGeneratedCover: clearGeneratedCover,
    );
  });

  Future<void> _upsert(
    String runId,
    IndexedMedia item, {
    required String identityKind,
    String? fallbackPoster,
    bool clearGeneratedCover = false,
  }) async {
    await database.customStatement(MediaIndexSql.clearChangedPlayback, [
      item.identity.sourceId,
      item.identity.localId,
      item.identity.sourceId,
      item.identity.localId,
      identityKind,
    ]);
    // MediaRepository.upsert retains missing descriptive fields. The original
    // scanner uses different ID prefixes for movie/episode/albumvideo/etc.; our
    // relative file key stays stable, so a kind change explicitly resets them.
    if (item.remote == null) {
      // A reclassified/reparented episode must not carry a confirmed match from
      // its old season/series. Clear only metadata owned by that association.
      await database.customStatement(
        '''
      UPDATE media SET year=NULL,overview=NULL
      WHERE source_id=? AND local_id=?
        AND EXISTS(SELECT 1 FROM local_episode_metadata e
          WHERE e.source_id=media.source_id AND e.local_id=media.local_id)
        AND (identity_kind!=? OR type!=? OR parent_id IS NOT ?
          OR season_number IS NOT ? OR episode_number IS NOT ?)
    ''',
        [
          item.identity.sourceId,
          item.identity.localId,
          identityKind,
          item.type,
          item.parentId,
          item.seasonNumber,
          item.episodeNumber,
        ],
      );
      await database.customStatement(
        '''
      DELETE FROM local_episode_metadata WHERE source_id=? AND local_id=?
        AND EXISTS(SELECT 1 FROM media WHERE source_id=? AND local_id=?
          AND (identity_kind!=? OR type!=? OR parent_id IS NOT ?
            OR season_number IS NOT ? OR episode_number IS NOT ?))
    ''',
        [
          item.identity.sourceId,
          item.identity.localId,
          item.identity.sourceId,
          item.identity.localId,
          identityKind,
          item.type,
          item.parentId,
          item.seasonNumber,
          item.episodeNumber,
        ],
      );
      if (item.isSeries) {
        // Clear episode-owned descriptions before the root FK cascades away
        // their provenance; local episode artwork was never owned by TMDB.
        await database.customStatement(
          '''
          UPDATE media SET year=NULL,overview=NULL
          WHERE (source_id,local_id) IN (
            SELECT e.source_id,e.local_id FROM media parent
              CROSS JOIN local_episode_metadata e INDEXED BY local_episode_series
            WHERE parent.source_id=? AND parent.local_id=?
              AND (parent.identity_kind!=? OR parent.type!=? OR parent.is_series!=?)
              AND e.source_id=parent.source_id AND e.series_local_id=parent.local_id)
        ''',
          [
            item.identity.sourceId,
            item.identity.localId,
            identityKind,
            item.type,
            item.isSeries ? 1 : 0,
          ],
        );
      }
      await database.customStatement(
        '''
      DELETE FROM local_series_metadata WHERE source_id=? AND local_id=?
        AND EXISTS(SELECT 1 FROM media WHERE source_id=? AND local_id=?
          AND (identity_kind!=? OR type!=? OR is_series!=?))
    ''',
        [
          item.identity.sourceId,
          item.identity.localId,
          item.identity.sourceId,
          item.identity.localId,
          identityKind,
          item.type,
          item.isSeries ? 1 : 0,
        ],
      );
    }
    await database.customStatement(
      '''
      DELETE FROM local_movie_metadata WHERE source_id=? AND local_id=?
        AND EXISTS (SELECT 1 FROM media WHERE source_id=? AND local_id=?
          AND (identity_kind!=? OR type!=?))
    ''',
      [
        item.identity.sourceId,
        item.identity.localId,
        item.identity.sourceId,
        item.identity.localId,
        identityKind,
        item.type,
      ],
    );
    final matched = item.remote != null
        ? '0'
        : '(EXISTS (SELECT 1 FROM local_movie_metadata lm '
              'WHERE lm.source_id=media.source_id AND lm.local_id=media.local_id) '
              'OR EXISTS (SELECT 1 FROM local_series_metadata lt '
              'WHERE lt.source_id=media.source_id AND lt.local_id=media.local_id) '
              'OR EXISTS (SELECT 1 FROM local_episode_metadata le '
              'WHERE le.source_id=media.source_id AND le.local_id=media.local_id))';
    String metadataValue(String column) => item.remote != null
        ? 'excluded.$column'
        : 'CASE WHEN $matched THEN media.$column '
              'WHEN media.identity_kind = excluded.identity_kind '
              'THEN COALESCE(excluded.$column, media.$column) ELSE excluded.$column END';
    final localCoverPattern = '${TmdbArtworkStore.localCoverPrefix}%';
    final posterValue = item.remote != null
        ? 'excluded.poster_path'
        : '''
          CASE

            WHEN media.poster_path LIKE '$localCoverPattern'
              AND (excluded.poster_path IS NOT NULL OR ${clearGeneratedCover ? 1 : 0} = 1)
              THEN excluded.poster_path
            WHEN ${fallbackPoster != null && item.posterPath == null ? 1 : 0} = 1
              THEN CASE
                WHEN media.poster_path IS NOT NULL AND media.poster_path NOT LIKE '$localCoverPattern'
                  AND media.identity_kind = excluded.identity_kind THEN media.poster_path
                ELSE excluded.poster_path
              END
            ELSE ${metadataValue('poster_path')}
          END
        ''';
    final (sourceId: sourceId, localId: localId) = item.identity;
    await database.customStatement(
      MediaIndexSql.upsert(
        title: 'CASE WHEN $matched THEN media.title ELSE excluded.title END',
        year: metadataValue('year'),
        originalTitle: metadataValue('original_title'),
        overview: metadataValue('overview'),
        poster: posterValue,
        backdrop: metadataValue('backdrop_path'),
      ),
      MediaIndexSql.mediaValues(
        sourceId,
        item,
        identityKind,
        fallbackPoster: fallbackPoster,
      ),
    );
    await database.customStatement(MediaIndexSql.stage, [runId, localId]);
    await database.customStatement(
      MediaIndexSql.initializePreferences,
      MediaIndexSql.preferenceValues(
        sourceId,
        item,
        DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );
    await database.customStatement(MediaIndexSql.touch, [
      sourceId,
      localId,
      DateTime.now().toUtc().millisecondsSinceEpoch,
    ]);
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    for (final token in _scans.values) {
      token.cancel();
    }
    await Future.wait(
      _pendingScans.toList().map((f) async {
        try {
          await f;
        } catch (_) {
          /* Caller handles scan failure. */
        }
      }),
    );
    await _maintenanceDone?.future;
    // Subscribers belong to the UI/provider container and may be paused while
    // their route is offstage. Waiting for them to consume `done` deadlocks
    // shutdown: the container cancels them only after this repository closes.
    // Stop accepting events now; drain our writes and database independently
    // of when an external subscriber resumes or cancels.
    unawaited(_changes.close());
    try {
      await database.close();
    } finally {
      await directoryGrants?.close();
    }
  }
}

Future<List<IndexedMedia>> _decodeIndexedRowsInBackground(
  List<Map<String, dynamic>> rows,
) => Isolate.run(() => rows.map(_indexedMediaFromSql).toList());
IndexedMedia _indexedMediaFromSql(Map<String, dynamic> r) => IndexedMedia(
  updatedAt: r['activity_updated_at'] == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          (r['activity_updated_at'] as int),
          isUtc: true,
        ),
  identity: (
    sourceId: (r['source_id'] as String),
    localId: (r['local_id'] as String),
  ),
  title: (r['title'] as String),
  type: (r['type'] as String),
  bytes: (r['bytes'] as int),
  modified: DateTime.fromMillisecondsSinceEpoch(
    (r['modified'] as int),
    isUtc: true,
  ),
  missing: (r['missing'] as int) != 0,
  year: (r['year'] as int?),
  seasonNumber: (r['season_number'] as int?),
  episodeNumber: (r['episode_number'] as int?),
  seriesDirectory: (r['series_directory'] as String?),
  isSeries: (r['is_series'] as int) != 0,
  parentId: (r['parent_id'] as String?),
  originalTitle: (r['original_title'] as String?),
  overview: (r['overview'] as String?),
  posterPath: (r['poster_path'] as String?),
  backdropPath: (r['backdrop_path'] as String?),
  remote: r['remote_metadata'] == null
      ? null
      : RemoteMediaMetadata.fromJson(
          jsonDecode(r['remote_metadata'] as String) as Map<String, dynamic>,
        ),
);
