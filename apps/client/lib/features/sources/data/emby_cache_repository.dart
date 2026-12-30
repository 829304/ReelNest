import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../api/emby/emby_quality.dart';
import '../../../api/remote_download.dart';
import '../../../api/emby/emby_subtitle.dart';
import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../sources/filesystem/media_file_policy.dart';
import '../../../storage/preference_store.dart';
import '../../../storage/runtime_storage_paths.dart';
import '../../playback/data/player_preferences_repository.dart';
import 'artwork_decode_queue.dart';
import 'remote_artwork_cache.dart';
import 'emby_connection_repository.dart';
import 'source_repository.dart';
import 'url_video_download.dart';
import 'url_video_repository.dart';
import '../domain/url_video.dart';

export 'remote_artwork_cache.dart' show ArtworkPriority;

enum VideoCacheTaskState {
  queued,
  downloading,
  paused,
  saving,
  complete,
  failed,
  cancelled,
}

typedef VideoCacheMaintenance = ({
  int staleRecords,
  int orphanBundles,
  int overLimit,
  int reclaimedBytes,
});

const _emptyMaintenance = (
  staleRecords: 0,
  orphanBundles: 0,
  overLimit: 0,
  reclaimedBytes: 0,
);

class VideoCacheTask {
  VideoCacheTask(this.item, this.quality);
  final IndexedMedia item;
  final EmbyVideoQuality quality;
  final token = newEmbyIdentity();
  bool get active => switch (state) {
    VideoCacheTaskState.queued ||
    VideoCacheTaskState.downloading ||
    VideoCacheTaskState.saving ||
    VideoCacheTaskState.paused => true,
    _ => false,
  };
  VideoCacheTaskState state = VideoCacheTaskState.queued;
  ScanCancellation cancellation = ScanCancellation();
  int received = 0;
  int? expected;
  String? etag, error;
  bool pauseRequested = false;
  bool cancellationCancelled = false;
  Future<void>? work;
  Timer? heartbeat;
  String? rootPath;
}

class CachedVideo {
  const CachedVideo(
    this.identity,
    this.bundle,
    this.filename,
    this.bytes,
    this.qualityLabel,
  );
  final MediaIdentity identity;
  final String bundle, filename, qualityLabel;
  final int bytes;
}

/// One current manifest shared by all desktop windows. SQL write locks cover
/// publishing and cleaning; uncommitted downloads live in a separate namespace.
class EmbyCacheRepository {
  EmbyCacheRepository({
    required this.sources,
    required this.connections,
    Future<Directory> Function()? cacheDirectory,
    this.maxImageBytes = 512 * 1024 * 1024,
    this.maxImageFiles = 6000,
    this.beforePublish,
    ArtworkDecodeQueue? decodeQueue,
  }) : decodes = decodeQueue ?? ArtworkDecodeQueue(),
       _ownsDecodes = decodeQueue == null,
       cacheDirectory =
           cacheDirectory ?? RuntimeStoragePaths.current.managedCache;
  final SourceRepository sources;
  final ArtworkDecodeQueue decodes;
  final bool _ownsDecodes;
  final EmbyConnectionRepository connections;
  final Future<Directory> Function() cacheDirectory;
  final int maxImageBytes, maxImageFiles;
  final Future<void> Function()? beforePublish;
  final tasks = ValueNotifier<Map<MediaIdentity, VideoCacheTask>>({});
  late final _artworkCache = RemoteArtworkCache(
    database: sources.database,
    connections: connections,
    decodes: decodes,
    imageRoot: imageRoot,
    writeLock: _writeLock,
    validFilename: _token,
    maxImageBytes: maxImageBytes,
    maxImageFiles: maxImageFiles,
  );
  void Function(String phase, int milliseconds)? _shutdownProgress;
  void _checkOpen() {
    if (_disposed) throw const ScanCancelled();
  }

  final _queue = <VideoCacheTask>[];
  bool _draining = false, _disposed = false;
  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;
  Future<Directory> imageRoot() => _root('ArtworkCache');
  @visibleForTesting
  int get queuedArtworkCount => _artworkCache.queuedCount;

  Future<Directory> videoRoot() async {
    return _root(
      'VideoCache',
      custom: await sources.database.preferenceValue(
        'global.videoCacheDirectoryPath',
      ),
    );
  }

  Future<Directory> _root(String name, {String? custom}) async {
    final base = custom == null ? await cacheDirectory() : Directory(custom);
    await base.create(recursive: true);
    final canonical = await base.resolveSymbolicLinks();
    final directory = Directory(p.join(canonical, name));
    await directory.create(recursive: true);
    if (!p.isWithin(canonical, await directory.resolveSymbolicLinks())) {
      throw const SourceFailure('缓存目录包含无效的链接。');
    }
    return directory;
  }

  static final _cacheToken = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  );
  static final _bundleFilename = RegExp(
    r'^video\.(?:[a-zA-Z0-9-]*\.-?[0-9]+\.)?[a-z0-9]{1,10}$',
  );

  bool _token(String value) => _cacheToken.hasMatch(value);
  Future<void> _writeLock() => sources.database.customStatement(
    "UPDATE video_cache_leases SET expires_at = expires_at WHERE owner = ''",
  );
  Future<Directory?> _cacheNamespace(Directory root, String name) async {
    final child = Directory(p.join(root.path, name));
    final type = await FileSystemEntity.type(child.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.directory ||
        !p.equals(child.path, await child.resolveSymbolicLinks())) {
      throw const SourceFailure('缓存路径包含无效的链接。');
    }
    return child;
  }

  Future<int?> _removeBundle(
    Directory root,
    String token, {
    bool staging = false,
    bool measure = false,
    bool requireManagedLayout = false,
  }) async {
    if (!_token(token)) throw const SourceFailure('缓存清单路径无效。');
    final parent = await _cacheNamespace(
      root,
      staging ? '.staging' : 'objects',
    );
    if (parent == null) return null;
    final target = Directory(p.join(parent.path, token));
    if (await FileSystemEntity.type(target.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return null;
    }
    if (await FileSystemEntity.type(target.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        !p.equals(target.path, await target.resolveSymbolicLinks())) {
      throw const SourceFailure('缓存路径包含无效的链接。');
    }
    var bytes = 0;
    if (measure || requireManagedLayout) {
      await for (final entity in target.list(followLinks: false)) {
        if (requireManagedLayout &&
            (entity is! File ||
                !_bundleFilename.hasMatch(p.basename(entity.path)))) {
          return null; // Leave unknown content intact, even in a UUID folder.
        }
        if (measure && entity is File) bytes += await entity.length();
      }
    }
    await target.delete(recursive: true);
    return bytes;
  }

  Future<Uint8List> artwork(
    String sourceId,
    String itemId, {
    bool backdrop = false,
    int index = 0,
    int? width,
    int revision = 0,
    ArtworkPriority priority = ArtworkPriority.visible,
  }) => _artworkCache.artwork(
    sourceId,
    itemId,
    backdrop: backdrop,
    index: index,
    width: width,
    revision: revision,
    priority: priority,
  );

  void promotePoster(String sourceId, String itemId, int revision) =>
      _artworkCache.promotePoster(sourceId, itemId, revision);

  Future<void> prewarm(Iterable<IndexedMedia> items, {int revision = 0}) =>
      _artworkCache.prewarm(items, revision: revision);

  /// A manifest record may outlive a disconnected or damaged cache file. Read
  /// without touching its volume so playback can distinguish a cache miss.
  Future<bool> hasRecord(MediaIdentity identity) async =>
      await sources.database
          .customSelect(
            'SELECT 1 FROM video_disk_cache WHERE source_id=? AND local_id=?',
            variables: [
              Variable(identity.sourceId),
              Variable(identity.localId),
            ],
          )
          .getSingleOrNull() !=
      null;

  Future<List<CachedVideo>> entries({MediaIdentity? identity}) =>
      _entries(identity: identity);

  Future<List<CachedVideo>> _entries({
    MediaIdentity? identity,
    Directory? root,
    bool skipInvalidPaths = false,
  }) async {
    final rows = await sources.database
        .customSelect(
          'SELECT * FROM video_disk_cache${identity == null ? '' : ' WHERE source_id = ? AND local_id = ?'}',
          variables: [
            if (identity != null) ...[
              Variable(identity.sourceId),
              Variable(identity.localId),
            ],
          ],
        )
        .get();
    if (rows.isEmpty) return [];
    final directory = root ?? await videoRoot();
    final result = <CachedVideo>[];
    for (final r in rows) {
      if (!p.equals(directory.path, r.read<String>('root'))) continue;
      final entry = CachedVideo(
        (
          sourceId: r.read<String>('source_id'),
          localId: r.read<String>('local_id'),
        ),
        r.read<String>('bundle'),
        r.read<String>('filename'),
        r.read<int>('bytes'),
        r.read<String>('quality_label'),
      );
      if (skipInvalidPaths && !_validVideoPath(entry)) continue;
      if (await _videoFile(directory, entry) != null) result.add(entry);
    }
    return result;
  }

  static final _videoFilename = RegExp(r'^video\.[a-z0-9]{1,10}$');

  bool _validVideoPath(CachedVideo entry) =>
      _token(entry.bundle) && _videoFilename.hasMatch(entry.filename);

  Future<File?> _videoFile(Directory root, CachedVideo entry) async {
    if (!_validVideoPath(entry)) {
      throw const SourceFailure('缓存清单路径无效。');
    }
    final file = File(
      p.join(root.path, 'objects', entry.bundle, entry.filename),
    );
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        !p.isWithin(root.path, await file.resolveSymbolicLinks()) ||
        await file.length() != entry.bytes) {
      return null;
    }
    return file;
  }

  Future<({String path, String? custom, double limit, int bytes, int count})>
  summary() async {
    final custom = await sources.database.preferenceValue(
      'global.videoCacheDirectoryPath',
    );
    final root = await videoRoot();
    final usage = await _storageSummary(root);
    return (
      path: root.path,
      custom: custom,
      limit: usage.limit,
      bytes: usage.bytes,
      count: usage.count,
    );
  }

  Future<void> setDirectory(String? path) async {
    await _root('VideoCache', custom: path);
    await sources.database.writePreference(
      'global.videoCacheDirectoryPath',
      path,
    );
    sources.traceChanged();
  }

  Future<void> setLimit(double gb) async {
    await PlayerPreferencesRepository(sources.database)
        .rememberNumber('videoCacheSizeLimitGB', gb.clamp(0, 4096));
    await maintenance();
  }

  Future<int> _bundleBytes(Directory root, String bundle) async {
    if (!_token(bundle)) throw const SourceFailure('缓存清单路径无效。');
    final directory = Directory(p.join(root.path, 'objects', bundle));
    if (!await directory.exists()) return 0;
    if (!p.isWithin(root.path, await directory.resolveSymbolicLinks())) {
      throw const SourceFailure('缓存路径无效。');
    }
    var bytes = 0;
    await for (final file in directory.list(followLinks: false)) {
      if (file is File) bytes += await file.length();
    }
    return bytes;
  }

  Future<({String path, String lease})?> acquire(MediaIdentity id) async {
    final cached = (await entries(identity: id)).firstOrNull;
    if (cached == null) return null;
    final root = await videoRoot();
    return sources.database.transaction(() async {
      await _writeLock();
      if (!(await entries(identity: id))
          .any((e) => e.identity == id && e.bundle == cached.bundle)) {
        return null;
      }
      if (!_token(cached.bundle) ||
          !RegExp(r'^video\.[a-z0-9]{1,10}$').hasMatch(cached.filename)) {
        throw const SourceFailure('缓存清单路径无效。');
      }
      final file = await _videoFile(root, cached);
      if (file == null) return null;
      final lease = newEmbyIdentity();
      await sources.database.customStatement(
        'INSERT INTO video_cache_leases(owner,bundle,expires_at) VALUES(?,?,?)',
        [lease, cached.bundle, _now() + 120000],
      );
      await sources.database.customStatement(
        'UPDATE video_disk_cache SET accessed_at=? WHERE source_id=? AND local_id=?',
        [_now(), id.sourceId, id.localId],
      );
      return (path: file.path, lease: lease);
    });
  }

  Future<void> renew(String owner) => sources.database.customStatement(
    'UPDATE video_cache_leases SET expires_at=? WHERE owner=?',
    [_now() + 120000, owner],
  );
  Future<void> release(String owner) => sources.database.customStatement(
    'DELETE FROM video_cache_leases WHERE owner=?',
    [owner],
  );
  void _notify() {
    if (!_disposed) tasks.value = {...tasks.value};
  }

  Future<void> enqueue(IndexedMedia item, EmbyVideoQuality quality) async {
    _checkOpen();
    final source = await sources.source(
      item.identity.sourceId,
      includeCounts: false,
    );
    if (source.kind.isEmbyCompatible) {
      (await connections.savedPolicy(source.id))
          .requireAccess(caching: true, transcode: !quality.original);
      _checkOpen();
    }
    final urlSource = source.kind == MediaSourceKind.url;
    if (urlSource &&
        !UrlVideoPolicy.isCacheable(
          await UrlVideoRepository(sources).location(item.identity),
        )) {
      throw const SourceFailure('仅 HTTP/HTTPS 视频直链支持离线缓存。');
    }
    final items = item.isSeries
        ? await sources.indexedChildren(item.identity)
        : [item];
    _checkOpen();
    for (final candidate in items) {
      if ((!urlSource && candidate.remote == null) ||
          candidate.isSeries ||
          candidate.type == 'music') {
        continue;
      }
      final current = tasks.value[candidate.identity];
      if (current?.active == true) continue;
      final selected = urlSource
          ? EmbyVideoQuality.source
          : EmbyVideoQuality.resolve(candidate, quality.id);
      final task = VideoCacheTask(candidate, selected);
      tasks.value = {...tasks.value, candidate.identity: task};
      _queue.add(task);
    }
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_draining || _disposed) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty && !_disposed) {
        final task = _queue.removeAt(0);
        if (task.state != VideoCacheTaskState.queued) continue;
        task.work = _download(task);
        await task.work;
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _download(VideoCacheTask task) async {
    Directory? root, staging;
    bool published = false;
    try {
      final source = await sources.source(
        task.item.identity.sourceId,
        includeCounts: false,
      );
      final url = source.kind == MediaSourceKind.url
          ? await UrlVideoRepository(sources).location(task.item.identity)
          : null;
      task.cancellation.check();
      root = await videoRoot();
      task.rootPath = root.path;
      task.heartbeat?.cancel();
      staging = Directory(p.join(root.path, '.staging', task.token));
      await staging.create(recursive: true);
      if (!p.isWithin(root.path, await staging.resolveSymbolicLinks())) {
        throw const SourceFailure('暂存路径无效。');
      }
      await sources.database.customStatement(
        'INSERT OR REPLACE INTO video_cache_staging VALUES(?,?,?)',
        [task.token, root.path, _now()],
      );
      task.heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(
          sources.database
              .customStatement(
                'UPDATE video_cache_staging SET touched_at=? WHERE token=?',
                [_now(), task.token],
              )
              .catchError((Object _) {}),
        );
      });
      final extension = url != null
          ? p.posix
                .extension(Uri.parse(url).path)
                .replaceFirst('.', '')
                .toLowerCase()
          : task.quality.original
          ? task.item.remote?.container?.trim().toLowerCase()
          : 'mp4';
      final filename =
          'video.${extension != null && RegExp(r'^[a-z0-9]{1,10}$').hasMatch(extension) && (url == null || MediaFilePolicy.videoExtensions.contains(extension)) ? extension : 'bin'}';
      final file = File(p.join(staging.path, filename));
      task.state = VideoCacheTaskState.downloading;
      _notify();
      var lastProgress = 0;
      void progress(RemoteDownloadProgress progress) {
        task.received = progress.received;
        task.expected = progress.expected;
        task.etag = progress.etag;
        if (_now() - lastProgress > 150) {
          lastProgress = _now();
          _notify();
        }
      }

      final result = url != null
          ? await downloadUrlVideo(
              url,
              file,
              task.cancellation,
              etag: task.etag,
              onProgress: progress,
            )
          : await connections.downloadVideo(
              task.item,
              file,
              task.cancellation,
              quality: task.quality,
              etag: task.etag,
              onProgress: progress,
            );
      task.cancellation.check();
      task.state = VideoCacheTaskState.saving;
      _notify();
      // Subtitle failure does not discard a successful video, matching original.
      try {
        final streams = url != null
            ? <EmbySubtitle>[]
            : await _subtitleWork(
                task,
                (token) =>
                    connections.subtitles(task.item, cancellation: token),
              );
        for (final stream in streams) {
          task.cancellation.check();
          try {
            final bytes = await _subtitleWork(
              task,
              (token) =>
                  connections.subtitle(task.item, stream, cancellation: token),
            );
            final language = (stream.language ?? 'und').replaceAll(
              RegExp(r'[^a-zA-Z0-9-]'),
              '-',
            );
            await File(
              p.join(
                staging.path,
                'video.$language.${stream.index}.${stream.extension}',
              ),
            ).writeAsBytes(bytes, flush: true);
          } on ScanCancelled {
            rethrow;
          } catch (_) {
            task.error = '视频已缓存，部分字幕未能保存。';
          }
        }
      } on ScanCancelled {
        rethrow;
      } catch (_) {
        task.error = '视频已缓存，字幕未能保存。';
      }
      task.cancellation.check();
      await beforePublish?.call();
      await sources.database.transaction(() async {
        await _writeLock();
        task.cancellation.check();
        await sources.media(
          task.item.identity,
        ); // Removed source/item cannot be resurrected.
        final objects = Directory(p.join(root!.path, 'objects'));
        await objects.create(recursive: true);
        if (!p.isWithin(root!.path, await objects.resolveSymbolicLinks())) {
          throw const SourceFailure('缓存目标路径无效。');
        }
        await staging!.rename(p.join(objects.path, task.token));
        await sources.database.customStatement(
          '''
          INSERT INTO video_disk_cache(source_id,local_id,bundle,root,filename,bytes,quality_id,quality_label,created_at,accessed_at)
          VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(source_id,local_id) DO UPDATE SET
            bundle=excluded.bundle,root=excluded.root,filename=excluded.filename,bytes=excluded.bytes,
            quality_id=excluded.quality_id,quality_label=excluded.quality_label,
            created_at=excluded.created_at,accessed_at=excluded.accessed_at
        ''',
          [
            task.item.identity.sourceId,
            task.item.identity.localId,
            task.token,
            root!.path,
            filename,
            result.received,
            task.quality.id,
            task.quality.label,
            _now(),
            _now(),
          ],
        );
        task.cancellation.check();
      });
      published = true;
      task.state = VideoCacheTaskState.complete;
      sources.traceChanged();
      try {
        if (!_disposed) await maintenance();
      } catch (_) {
        task.error ??= '视频已缓存，容量清理未能完成。';
      }
    } catch (error) {
      if (task.pauseRequested && !published) {
        task.state = VideoCacheTaskState.paused;
      } else if (task.cancellationCancelled) {
        task.state = VideoCacheTaskState.cancelled;
      } else {
        task.state = VideoCacheTaskState.failed;
        task.error = error is SourceFailure
            ? error.message
            : '缓存保存失败，请检查目录权限和磁盘空间。';
      }
    } finally {
      if (task.state != VideoCacheTaskState.paused) {
        task.heartbeat?.cancel();
        task.heartbeat = null;
      }
      if (root != null && task.state != VideoCacheTaskState.paused) {
        try {
          if (!published) await _removeBundle(root, task.token);
          await _discardStaging(root, task.token);
        } catch (_) {
          /* Recognizable staging/orphans can be maintained later. */
        }
      }
      _notify();
    }
  }

  Future<T> _subtitleWork<T>(
    VideoCacheTask task,
    Future<T> Function(ScanCancellation) work,
  ) async {
    final token = ScanCancellation();
    return awaitWithCancellation(
      task.cancellation,
      () => work(token).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          token.cancel();
          throw const SourceFailure('字幕下载超时。');
        },
      ),
      onCancel: token.cancel,
    );
  }

  void pause(VideoCacheTask task) {
    if (![
      VideoCacheTaskState.queued,
      VideoCacheTaskState.downloading,
    ].contains(task.state)) {
      return;
    }
    task.pauseRequested = true;
    task.cancellation.cancel();
    if (task.state == VideoCacheTaskState.queued) {
      task.state = VideoCacheTaskState.paused;
    }
    _notify();
  }

  Future<void> resume(VideoCacheTask task) async {
    await task.work;
    if (task.state != VideoCacheTaskState.paused || _disposed) return;
    if (task.item.remote != null) {
      (await connections.savedPolicy(task.item.identity.sourceId))
          .requireAccess(caching: true, transcode: !task.quality.original);
      if (task.state != VideoCacheTaskState.paused ||
          _disposed ||
          task.cancellationCancelled) {
        return;
      }
    }
    task.pauseRequested = false;
    task.cancellationCancelled = false;
    task.cancellation = ScanCancellation();
    task.state = VideoCacheTaskState.queued;
    _queue.add(task);
    _notify();
    unawaited(_drain());
  }

  Future<void> cancel(VideoCacheTask task) async {
    task.pauseRequested = false;
    task.cancellationCancelled = true;
    task.cancellation.cancel();
    await task.work;
    task.state = VideoCacheTaskState.cancelled;
    task.heartbeat?.cancel();
    task.heartbeat = null;
    try {
      final root = task.rootPath == null
          ? await videoRoot()
          : Directory(task.rootPath!);
      await _discardStaging(root, task.token);
    } catch (_) {}
    _notify();
  }

  Future<void> _discardStaging(Directory root, String token) async {
    await _removeBundle(root, token, staging: true);
    await sources.database.customStatement(
      'DELETE FROM video_cache_staging WHERE token=?',
      [token],
    );
  }

  Future<void> maintenance({
    bool clear = false,
    MediaIdentity? remove,
    String? protectedBundle,
  }) async {
    await _maintain(
      clear: clear,
      remove: remove,
      protectedBundle: protectedBundle,
    );
  }

  Future<VideoCacheMaintenance> organizeVideoCache() async {
    _checkOpen();
    final result = await _maintain(report: true);
    _checkOpen();
    return result;
  }

  Future<VideoCacheMaintenance> _maintain({
    bool clear = false,
    MediaIdentity? remove,
    String? protectedBundle,
    bool report = false,
  }) async {
    if (_disposed) return _emptyMaintenance;
    var staleRecords = 0, orphanBundles = 0, reclaimedBytes = 0;
    final evicted = <String>{};
    final root = await sources.database.transaction(() async {
      await _writeLock();
      if (_disposed) return null;
      final root = await videoRoot();
      // Check both namespaces before changing any manifest records.
      await _cacheNamespace(root, 'objects');
      await _cacheNamespace(root, '.staging');
      await sources.database.customStatement(
        'DELETE FROM video_cache_leases WHERE expires_at < ?',
        [_now()],
      );
      final leased =
          (await sources.database
                  .customSelect('SELECT bundle FROM video_cache_leases')
                  .get())
              .map((r) => r.read<String>('bundle'))
              .toSet();
      final list = await _entries(root: root, skipInvalidPaths: true);
      if (remove != null &&
          list.any((e) => e.identity == remove && leased.contains(e.bundle))) {
        throw const SourceFailure('此缓存正在播放，请关闭播放器后重试。');
      }
      final preferences = PlayerPreferencesRepository(sources.database);
      final limit =
          ((await preferences.number('videoCacheSizeLimitGB', 0)) *
                  1024 *
                  1024 *
                  1024)
              .round();
      final threshold = await preferences.watchedThreshold;
      final tracked = await sources.database
          .customSelect(
            '''
            SELECT c.bundle, c.source_id, c.local_id, EXISTS (
              SELECT 1 FROM media m
              WHERE m.source_id=c.source_id AND m.local_id=c.local_id
            ) AS indexed
            FROM video_disk_cache c WHERE c.root=?
            ''',
            variables: [Variable(root.path)],
          )
          .get();
      final protectedIdentities = {
        for (final task in tasks.value.values)
          if (task.active) task.item.identity,
      };
      bool redownloading(MediaIdentity identity) =>
          !clear &&
          remove == null &&
          (protectedIdentities.contains(identity) ||
              tasks.value[identity]?.active == true);
      final protected = {...leased, ?protectedBundle};
      final validBundles = list.map((e) => e.bundle).toSet();
      final stale = <String>{};
      for (final row in tracked) {
        if (_disposed) return null;
        final bundle = row.read<String>('bundle');
        final identity = (
          sourceId: row.read<String>('source_id'),
          localId: row.read<String>('local_id'),
        );
        if ((!validBundles.contains(bundle) || row.read<int>('indexed') == 0) &&
            !protected.contains(bundle) &&
            !redownloading(identity)) {
          await sources.database.customStatement(
            'DELETE FROM video_disk_cache WHERE root=? AND bundle=?',
            [root.path, bundle],
          );
          staleRecords++;
          stale.add(bundle);
        }
      }
      list.removeWhere((entry) => stale.contains(entry.bundle));
      final hintRows = await sources.database
          .customSelect(
            '''
        SELECT c.bundle, c.accessed_at, s.watched, s.position_ms, s.duration_ms, s.last_played_at
        FROM video_disk_cache c LEFT JOIN playback_states s USING(source_id,local_id)
        WHERE c.root=?
      ''',
            variables: [Variable(root.path)],
          )
          .get();
      final hints = {
        for (final row in hintRows) row.read<String>('bundle'): row,
      };
      int score(String bundle) {
        final r = hints[bundle]!;
        final recent =
            (r.readNullable<int>('last_played_at') ?? 0) >
            _now() - 30 * 86400000;
        final duration = r.readNullable<int>('duration_ms') ?? 0;
        final watched =
            r.readNullable<int>('watched') == 1 ||
            (duration > 0 &&
                (r.readNullable<int>('position_ms') ?? 0) / duration >=
                    threshold);
        return watched && !recent
            ? 3
            : !recent
            ? 2
            : watched
            ? 1
            : 0;
      }

      list.sort((a, b) {
        final result = score(b.bundle).compareTo(score(a.bundle));
        if (result != 0) return result;
        return hints[a.bundle]!
            .read<int>('accessed_at')
            .compareTo(hints[b.bundle]!.read<int>('accessed_at'));
      });
      final sizes = <String, int>{};
      for (final entry in list) {
        if (_disposed) return null;
        sizes[entry.bundle] = await _bundleBytes(root, entry.bundle);
      }
      var total = sizes.values.fold<int>(0, (a, b) => a + b);
      for (final entry in list) {
        if (_disposed) return null;
        if (protected.contains(entry.bundle) || redownloading(entry.identity)) {
          continue;
        }
        if (clear || entry.identity == remove || (limit > 0 && total > limit)) {
          await sources.database.customStatement(
            'DELETE FROM video_disk_cache WHERE source_id=? AND local_id=?',
            [entry.identity.sourceId, entry.identity.localId],
          );
          evicted.add(entry.bundle);
          total -= sizes[entry.bundle] ?? 0;
        }
      }
      return root;
    });
    if (root == null) return _emptyMaintenance;

    // Commit manifest changes before unlinking files. A failed disk sweep can
    // be retried without restoring records for bundles already removed.
    try {
      await sources.database.transaction(() async {
        await _writeLock();
        if (_disposed) return;
        // A competing caller may have changed the configured cache location.
        if (!p.equals((await videoRoot()).path, root.path)) {
          throw const SourceFailure('缓存位置已更改，请重试清理。');
        }
        final leased = await sources.database
            .customSelect(
              'SELECT bundle FROM video_cache_leases WHERE expires_at >= ?',
              variables: [Variable(_now())],
            )
            .get();
        final stagingRows = await sources.database
            .customSelect(
              'SELECT * FROM video_cache_staging WHERE root=?',
              variables: [Variable(root.path)],
            )
            .get();
        final activeTokens = {
          for (final task in tasks.value.values)
            if (task.active) task.token,
        };
        final staleBefore = _now() - 86400000;
        for (final row in stagingRows) {
          if (_disposed) return;
          final token = row.read<String>('token');
          if (row.read<int>('touched_at') >= staleBefore ||
              activeTokens.contains(token)) {
            continue;
          }
          final bytes = await _removeBundle(
            root,
            token,
            staging: true,
            measure: report,
            requireManagedLayout: true,
          );
          if (bytes != null) {
            orphanBundles++;
            reclaimedBytes += bytes;
          }
          await sources.database.customStatement(
            'DELETE FROM video_cache_staging WHERE token=?',
            [row.read<String>('token')],
          );
        }
        final registered = stagingRows
            .map((r) => r.read<String>('token'))
            .toSet();
        final stagingRoot = await _cacheNamespace(root, '.staging');
        if (stagingRoot != null) {
          await for (final entity in stagingRoot.list(followLinks: false)) {
            if (_disposed) return;
            final token = p.basename(entity.path);
            if (entity is! Directory ||
                !_token(token) ||
                registered.contains(token) ||
                activeTokens.contains(token)) {
              continue;
            }
            final stat = await entity.stat();
            if (stat.modified.millisecondsSinceEpoch < staleBefore) {
              final bytes = await _removeBundle(
                root,
                token,
                staging: true,
                measure: report,
                requireManagedLayout: true,
              );
              if (bytes != null) {
                orphanBundles++;
                reclaimedBytes += bytes;
              }
            }
          }
        }
        final keep = {
          for (final row in leased) row.read<String>('bundle'),
          for (final row
              in await sources.database
                  .customSelect(
                    'SELECT bundle FROM video_disk_cache WHERE root=?',
                    variables: [Variable(root.path)],
                  )
                  .get())
            row.read<String>('bundle'),
          ...activeTokens,
          ?protectedBundle,
          for (final r
              in await sources.database
                  .customSelect('SELECT token FROM video_cache_staging')
                  .get())
            r.read<String>('token'),
        };
        final objects = await _cacheNamespace(root, 'objects');
        if (objects != null) {
          await for (final entity in objects.list(followLinks: false)) {
            if (_disposed) return;
            final token = p.basename(entity.path);
            if (entity is Directory && _token(token) && !keep.contains(token)) {
              final bytes = await _removeBundle(
                root,
                token,
                measure: report,
                requireManagedLayout: true,
              );
              if (bytes != null) {
                if (!evicted.contains(token)) orphanBundles++;
                reclaimedBytes += bytes;
              }
            }
          }
        }
      });
    } finally {
      sources.traceChanged();
    }
    return (
      staleRecords: staleRecords,
      orphanBundles: orphanBundles,
      overLimit: evicted.length,
      reclaimedBytes: reclaimedBytes,
    );
  }

  /// The original cleanup removes empty artwork directories only.
  Future<int> removeEmptyArtworkCache() async {
    _checkOpen();
    return sources.database.transaction(() async {
      await _writeLock();
      _checkOpen();
      final root = Directory(
        await (await cacheDirectory()).resolveSymbolicLinks(),
      );
      final artwork = await _cacheNamespace(root, 'ArtworkCache');
      if (artwork == null || !await artwork.list(followLinks: false).isEmpty) {
        return 0;
      }
      await artwork.delete();
      return 1;
    });
  }

  /// Clear task records only; managed files and active work are unchanged.
  void clearFinished() => _removeFinished((_) => true);

  int trimFinished(Set<String> obsoleteIds) =>
      _removeFinished(obsoleteIds.contains);

  int _removeFinished(bool Function(String id) matches) {
    if (_disposed) return 0;
    final current = tasks.value;
    final kept = Map.fromEntries(
      current.entries.where(
        (e) => e.value.active || !matches('cache:${e.value.token}'),
      ),
    );
    final removed = current.length - kept.length;
    if (removed > 0) tasks.value = kept;
    return removed;
  }

  Future<({int count, int bytes, double limit})> storageSummary() =>
      _storageSummary(null);

  Future<({int count, int bytes, double limit})> _storageSummary(
    Directory? directory,
  ) async {
    final list = await entries();
    var bytes = 0;
    if (list.isNotEmpty) {
      final root = directory ?? await videoRoot();
      for (final entry in list) {
        bytes += await _bundleBytes(root, entry.bundle);
      }
    }
    final limit = await PlayerPreferencesRepository(sources.database)
        .number('videoCacheSizeLimitGB', 0);
    return (count: list.length, bytes: bytes, limit: limit);
  }

  Future<void>? _disposing;
  Future<void> dispose({
    void Function(String phase, int milliseconds)? onProgress,
  }) {
    _shutdownProgress ??= onProgress;
    return _disposing ??= _dispose();
  }

  Future<void> _dispose() async {
    _disposed = true;
    _artworkCache.beginShutdown(_shutdownProgress);
    if (_ownsDecodes) decodes.dispose();
    final shutdownWatch = Stopwatch()..start();
    _artworkCache.cancelDownloads();
    for (final task in tasks.value.values) {
      task.heartbeat?.cancel();
      task.cancellationCancelled = true;
      task.cancellation.cancel();
    }
    _artworkCache.releaseWaiters();
    await Future.wait(
      tasks.value.values.map((t) async {
        await t.work;
      }),
    );
    _shutdownProgress?.call('video_tasks', shutdownWatch.elapsedMilliseconds);
    shutdownWatch.reset();
    await _artworkCache.waitForDownloads();
    _shutdownProgress?.call("image_tasks", shutdownWatch.elapsedMilliseconds);
    tasks.dispose();
  }
}
