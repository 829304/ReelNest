import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../api/emby/emby_playback.dart';
import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../domain/ftp_location.dart';
import '../../../sources/ftp/ftp_playback_proxy.dart';
import '../../../sources/ftp/ftp_file_editor.dart';
import '../../../sources/ftp/ftp_client.dart';
import '../../sources/data/ftp_source_repository.dart';
import '../../../domain/remote_media_metadata.dart';
import '../../../storage/library_database.dart';
import '../../../platform/directory_safety.dart';
import '../../metadata/data/metadata_history_repository.dart';
import '../../metadata/data/tmdb_artwork_store.dart';
import '../../metadata/domain/metadata_history.dart';
import '../../sources/data/emby_connection_repository.dart';
import '../../sources/data/source_repository.dart';
import '../domain/music_library.dart';
import '../domain/music_tag_apply_result.dart';
import 'music_tag_writer.dart';
import 'music_tags.dart';
import 'ftp_music_tags.dart';

typedef MusicRemotePlayback = ({IndexedMedia item, String sessionId});

class MusicPlaybackAsset {
  const MusicPlaybackAsset(
    this.path,
    this.track, {
    this.remote,
    this.allowEqualizer = false,
    this.ftp,
  });

  final String path;
  final MusicTrack track;
  final MusicRemotePlayback? remote;
  final bool allowEqualizer;
  final FtpPlaybackProxy? ftp;
}

class MusicRepository {
  MusicRepository(
    this.sources, {
    TmdbArtworkStore? artwork,
    MusicTagWriter? tagWriter,
    this.connections,
    this.ftpClient = const FtpClient(),
    this.ftpCredentials = loadFtpCredentials,
    this.ftpEditor = const FtpFileEditor(),
  }) : _artwork = artwork ?? TmdbArtworkStore(),
       _tagWriter = tagWriter ?? MusicTagWriter();

  final EmbyConnectionRepository Function()? connections;
  final FtpClient ftpClient;
  final Future<FtpCredentials> Function(MediaSource) ftpCredentials;
  final FtpFileEditor ftpEditor;

  final SourceRepository sources;
  LibraryDatabase get database => sources.database;
  final TmdbArtworkStore _artwork;
  final MusicTagWriter _tagWriter;
  final _tagWrites = SerialTaskQueue();
  final _ftpTagToken = ScanCancellation();
  late final _ftpTags = FtpMusicTags(ftpClient, temporary: ftpEditor.temporary);
  final _changes = StreamController<int>.broadcast();
  final _artworkPaths = <String, String>{};
  int _revision = 0;
  bool _closed = false;
  Future<void>? _refreshing;
  int? _wantedRevision, _readRevision;

  Stream<int> get changes => _changes.stream;

  static const _from = '''
    FROM media m JOIN sources s ON s.id = m.source_id
    LEFT JOIN music_track_tags t ON t.source_id=m.source_id AND t.local_id=m.local_id
      AND t.modified=m.modified AND t.bytes=m.bytes
  ''';

  static const _localMusic = '''
    WHERE m.type='music' AND m.is_series=0 AND m.missing=0
      AND s.kind IN ('localFolder', 'removableDrive', 'mountedNas', 'networkDevice', 'ftp')
      AND s.media_type IN ('auto', 'music')
  ''';

  static const _scope = '$_from $_localMusic';

  static const _tracks =
      '''
    SELECT m.source_id,m.local_id,s.location,s.kind,m.bytes,
      COALESCE(json_extract(x.metadata,'\$.title'),t.title,m.title) AS title,
      COALESCE(json_extract(x.metadata,'\$.artist'),t.artist) AS artist,
      COALESCE(json_extract(x.metadata,'\$.album'),t.album) AS album,
      COALESCE(json_extract(x.metadata,'\$.genre'),t.genre) AS genre,
      COALESCE(json_extract(x.metadata,'\$.trackNumber'),t.track_number) AS track_number,
      COALESCE(json_extract(x.metadata,'\$.year'),t.year) AS year,
      t.duration_ms,t.artwork_ref AS embedded_artwork_ref,
      COALESCE(t.artwork_ref,json_extract(x.metadata,'\$.artworkRef')) AS artwork_ref,
      json_extract(x.metadata,'\$.metadataProvider') AS metadata_provider,
      h.last_played_at,h.play_count,
      x.favorite,COALESCE(x.added_at,a.updated_at,m.modified) AS added_at
    $_from
    LEFT JOIN music_play_history h ON h.source_id=m.source_id AND h.local_id=m.local_id
    LEFT JOIN music_track_extras x ON x.source_id=m.source_id AND x.local_id=m.local_id
    LEFT JOIN media_activity a ON a.source_id=m.source_id AND a.local_id=m.local_id
    $_localMusic
  ''';

  static const _remoteFrom = '''
    FROM media m JOIN sources s ON s.id=m.source_id
    JOIN remote_media_metadata r ON r.source_id=m.source_id AND r.local_id=m.local_id
  ''';

  static const _remoteScope = r'''
    WHERE m.type='music' AND m.is_series=0 AND m.missing=0
      AND s.kind IN ('emby','jellyfin','plex')
      AND (NOT EXISTS (SELECT 1 FROM json_each(s.options, '$.selectedEmbyLibraryIDs'))
        OR json_extract(r.value, '$.libraryId') IN
          (SELECT value FROM json_each(s.options, '$.selectedEmbyLibraryIDs')))
  ''';

  static const _remoteTracks =
      '''
    SELECT m.source_id,m.local_id,m.title,m.year,m.poster_path,s.last_scan,
      r.value AS remote_metadata, h.last_played_at,h.play_count,
      x.cleared_remote_at, COALESCE(x.added_at,a.updated_at,m.modified) AS added_at,
      json_extract(s.options, '\$.remoteTraceSyncMode') AS trace_mode
    $_remoteFrom
    LEFT JOIN music_play_history h ON h.source_id=m.source_id AND h.local_id=m.local_id
    LEFT JOIN music_track_extras x ON x.source_id=m.source_id AND x.local_id=m.local_id
    LEFT JOIN media_activity a ON a.source_id=m.source_id AND a.local_id=m.local_id
    $_remoteScope
  ''';

  Future<MusicLibrarySnapshot> loadRemote(String sourceId) async {
    final rows = await database
        .customSelect(
          '$_remoteTracks AND m.source_id=?',
          variables: [Variable(sourceId)],
        )
        .get();
    return MusicLibrarySnapshot(rows.map(_remoteTrack));
  }

  Future<bool> hasRemoteTracks(String sourceId) async =>
      await database
          .customSelect(
            'SELECT 1 $_remoteFrom $_remoteScope AND m.source_id=? LIMIT 1',
            variables: [Variable(sourceId)],
          )
          .getSingleOrNull() !=
      null;

  Future<bool> needsRemoteTrackNumbers(String sourceId) async =>
      await database
          .customSelect(
            '''SELECT 1 $_remoteFrom $_remoteScope AND m.source_id=?
          AND json_type(r.value, '\$.trackNumber') IS NULL LIMIT 1''',
            variables: [Variable(sourceId)],
          )
          .getSingleOrNull() !=
      null;

  Future<void> setFavorite(MusicTrack track, bool favorite) async {
    final id = track.identity;
    if (track.remote) {
      final connect = connections;
      if (connect == null || await _remoteRow(id) == null) {
        throw const SourceFailure('此曲目已不在音乐库中。');
      }
      await connect().setFavorite(id, favorite);
      return;
    }
    await database.customStatement(
      '''
      INSERT INTO music_track_extras(source_id,local_id,favorite)
      SELECT m.source_id,m.local_id,? $_scope AND m.source_id=? AND m.local_id=?
      ON CONFLICT(source_id,local_id) DO UPDATE SET favorite=excluded.favorite
    ''',
      [favorite ? 1 : 0, id.sourceId, id.localId],
    );
    _publish();
  }

  Future<int> clearHistory(String sourceId, Iterable<MusicTrack> tracks) async {
    final ids = tracks
        .where((track) => track.remote && track.identity.sourceId == sourceId)
        .map((track) => track.identity)
        .toSet();
    final cleared = <MediaIdentity>[];
    await database.transaction(() async {
      for (final id in ids) {
        final row = await _remoteRow(id);
        if (row == null || _remoteTrack(row).lastPlayedAt == null) continue;
        final metadata = RemoteMediaMetadata.fromJson(
          jsonDecode(row.read<String>('remote_metadata'))
              as Map<String, dynamic>,
        );
        final cutoff = metadata.lastPlayedAt?.millisecondsSinceEpoch ?? 0;
        await database.customStatement(
          '''
          INSERT INTO music_track_extras(source_id,local_id,cleared_remote_at)
          VALUES (?,?,?)
          ON CONFLICT(source_id,local_id) DO UPDATE SET
            cleared_remote_at=MAX(COALESCE(cleared_remote_at,0),excluded.cleared_remote_at)
        ''',
          [id.sourceId, id.localId, cutoff],
        );
        // History clearing and play-count reset are separate operations.
        await database.customStatement(
          'UPDATE music_play_history SET last_played_at=0 WHERE source_id=? AND local_id=?',
          [id.sourceId, id.localId],
        );
        cleared.add(id);
      }
    });
    if (cleared.isEmpty) return 0;
    sources.traceChanged(sourceIds: [sourceId]);
    final connect = connections;
    return connect == null
        ? 0
        : await connect().markPlayed(cleared, false, clearHistory: true);
  }

  Future<({String reference, String path})> stageTagArtwork(
    Uint8List bytes,
  ) async {
    final reference = await _artwork.save(bytes);
    return (reference: reference, path: (await _artwork.file(reference)).path);
  }

  Future<MusicTagApplyResult> applyTags(
    MusicTrack track,
    Map<String, Object?> tags, {
    String? artworkReference,
    bool writeFileTags = false,
    ScanCancellation? cancellation,
  }) => _tagWrites.run(() async {
    cancellation?.check();
    if (track.remote) throw const SourceFailure('远程曲目由服务器管理。');
    final current = await _localTrackRow(track.identity);
    if (current == null) throw const SourceFailure('曲目已从本地媒体库移除。');
    final latestTags = {
      for (final key in [
        'title',
        'artist',
        'album',
        'genre',
        'year',
        'trackNumber',
        'lyrics',
        'metadataProvider',
        'externalId',
      ])
        if (tags[key] != null) key: tags[key],
    };
    String? artworkPath;
    if (artworkReference != null &&
        current.readNullable<String>('embedded_artwork_ref') == null) {
      final cover = await _artwork.file(artworkReference);
      if (!await cover.exists()) throw const SourceFailure('预览封面已不可用，请重新匹配。');
      artworkPath = cover.path;
      latestTags['artworkRef'] = artworkReference;
    }
    if (!writeFileTags) {
      cancellation?.check();
      await supplement(track, latestTags);
      return const MusicTagApplyResult();
    }
    final location = current.read<String>('location');
    final written = current.read<String>('kind') == MediaSourceKind.ftp.name
        ? await _writeFtpTags(
            track.identity,
            location,
            latestTags,
            artworkPath,
            cancellation,
          )
        : await _writeLocalTags(
            track.identity,
            location,
            latestTags,
            artworkPath,
            cancellation,
          );
    try {
      await _supplement(
        track,
        latestTags,
        origin: written.didWriteFile
            ? MetadataCorrectionOrigin.musicFile
            : MetadataCorrectionOrigin.musicIndex,
      );
    } catch (_) {
      if (!written.didWriteFile) rethrow;
      throw const SourceFailure('音频文件已写入，媒体库更新失败。请重新扫描此来源。');
    }
    return MusicTagApplyResult(
      didWriteFile: written.didWriteFile,
      warning: written.warning,
    );
  });

  Future<MusicFileTagWriteResult> _writeFtpTags(
    MediaIdentity identity,
    String location,
    Map<String, Object?> tags,
    String? artworkPath,
    ScanCancellation? cancellation,
  ) async {
    final source = await sources.source(
      identity.sourceId,
      includeCounts: false,
    );
    if (source.kind != MediaSourceKind.ftp || source.location != location) {
      throw const SourceFailure('FTP 媒体源已改变，请重新打开曲目。');
    }
    final account = await ftpCredentials(source);
    final token = cancellation ?? ScanCancellation();
    return ftpEditor.edit(
      FtpLocation.parse(location).file(identity.localId),
      account,
      maximumBytes: 512 * 1024 * 1024,
      mustExist: true,
      cancellation: token,
      validate: () async {
        final latest = await _localTrackRow(identity);
        if (latest == null ||
            latest.read<String>('location') != location ||
            latest.read<String>('kind') != MediaSourceKind.ftp.name ||
            sources.isScanning(identity.sourceId)) {
          throw const SourceFailure('FTP 曲目或来源状态已改变，已停止写回。');
        }
      },
      prepare: (file) async {
        final result = await _tagWriter.write(
          file.path,
          tags,
          artworkPath: artworkPath,
          cancellation: token,
        );
        return (result: result, publish: result.didWriteFile);
      },
    );
  }

  Future<MusicFileTagWriteResult> _writeLocalTags(
    MediaIdentity identity,
    String location,
    Map<String, Object?> tags,
    String? artworkPath,
    ScanCancellation? cancellation,
  ) async {
    final path = await _tagPath(identity, location);
    return _tagWriter.write(
      path,
      tags,
      artworkPath: artworkPath,
      cancellation: cancellation,
      validate: () async {
        final latest = await _localTrackRow(identity);
        if (latest == null ||
            !p.equals(latest.read<String>('location'), location) ||
            !p.equals(await _tagPath(identity, location), path)) {
          throw const SourceFailure('曲目或媒体源已发生变化，请重新打开后重试。');
        }
      },
    );
  }

  Future<void> supplement(MusicTrack track, Map<String, Object?> tags) =>
      _supplement(track, tags, origin: MetadataCorrectionOrigin.musicIndex);

  Future<void> _supplement(
    MusicTrack track,
    Map<String, Object?> tags, {
    required MetadataCorrectionOrigin origin,
  }) async {
    final id = track.identity;
    if (track.remote) throw const SourceFailure('远程曲目由服务器管理。');
    final history = MetadataHistoryRepository(sources);
    await database.transaction(() async {
      final before = await history.snapshot(id, MetadataHistoryTarget.music);
      final updated = await database.customUpdate(
        '''
        INSERT INTO music_track_extras(source_id,local_id,metadata)
        SELECT m.source_id,m.local_id,? $_scope AND m.source_id=? AND m.local_id=?
        ON CONFLICT(source_id,local_id) DO UPDATE SET
          metadata=json_patch(COALESCE(metadata,'{}'),excluded.metadata)
        ''',
        variables: [
          Variable(jsonEncode(tags)),
          Variable(id.sourceId),
          Variable(id.localId),
        ],
      );
      if (updated == 0) throw const SourceFailure('曲目已从本地媒体库移除。');
      await history.record(id, origin, [before]);
    });
    sources.libraryPreferencesChanged([id.sourceId]);
    _publish();
  }

  Future<String?> lyrics(MusicTrack track) async {
    if (track.remote) return null;
    final id = track.identity;
    final source = await sources.source(id.sourceId, includeCounts: false);
    if (source.kind == MediaSourceKind.ftp) {
      final saved = await _storedLyrics(id);
      try {
        final row = await _localTrackRow(id);
        if (row == null) return saved;
        final file = FtpLocation.parse(source.location).file(id.localId);
        final account = await ftpCredentials(source);
        return await _ftpTags.sidecarLyrics(file, account, _ftpTagToken) ??
            saved ??
            await _ftpTags.embeddedLyrics(
              file,
              account,
              row.read<int>('bytes'),
              _ftpTagToken,
            );
      } catch (_) {
        return saved;
      }
    }
    if (!await _canReadSource(source.id, source.location)) return null;
    final path = await _resolveFile(source.location, id.localId);
    if (path == null) return null;
    for (final extension in ['.lrc', '.txt']) {
      final safe = await _resolveFile(
        source.location,
        p.posix.setExtension(id.localId, extension),
      );
      if (safe == null) continue;
      try {
        final handle = await File(safe).open();
        try {
          const limit = 1024 * 1024;
          final bytes = await handle.read(limit + 1);
          if (bytes.length > limit) continue;
          final value = utf8.decode(bytes).trim();
          if (value.isNotEmpty) return value;
        } finally {
          await handle.close();
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return await _storedLyrics(id) ?? await readEmbeddedMusicLyrics(path);
  }

  Future<String?> _storedLyrics(MediaIdentity id) async {
    final stored = await database
        .customSelect(
          '''
      SELECT json_extract(metadata,'\$.lyrics') AS lyrics FROM music_track_extras
      WHERE source_id=? AND local_id=?
    ''',
          variables: [Variable(id.sourceId), Variable(id.localId)],
        )
        .getSingleOrNull();
    return stored?.readNullable<String>('lyrics');
  }

  Future<MusicTags?> embeddedTags(MusicTrack track) async {
    if (track.remote) return null;
    final id = track.identity;
    final source = await sources.source(id.sourceId, includeCounts: false);
    if (source.kind == MediaSourceKind.ftp) {
      final row = await _localTrackRow(id);
      if (row == null) return null;
      return _ftpTags.read(
        FtpLocation.parse(source.location).file(id.localId),
        await ftpCredentials(source),
        row.read<int>('bytes'),
        _ftpTagToken,
      );
    }
    if (!await _canReadSource(source.id, source.location)) return null;
    final path = await _resolveFile(source.location, id.localId);
    if (path == null) return null;
    return (await readMusicTags([path])).single;
  }

  Future<MusicLibrarySnapshot> load() async {
    final rows = await database.customSelect(_tracks).get();
    final references = rows
        .map((row) => row.readNullable<String>('artwork_ref'))
        .nonNulls
        .toSet()
        .difference(_artworkPaths.keys.toSet())
        .toList();
    for (var offset = 0; offset < references.length && !_closed; offset += 16) {
      await Future.wait(references.skip(offset).take(16).map(_resolveArtwork));
    }
    return MusicLibrarySnapshot(rows.map(_track));
  }

  Future<List<MusicTrack>> restoreQueue(List<MediaIdentity> ids) async {
    if (ids.isEmpty) return const [];
    final found = <MediaIdentity, MusicTrack>{};
    for (var offset = 0; offset < ids.length && !_closed; offset += 200) {
      final group = ids.skip(offset).take(200).toList();
      final placeholders = List.filled(group.length, '(?, ?)').join(', ');
      final filter = ' AND (m.source_id,m.local_id) IN ($placeholders)';
      final variables = [
        for (final id in group) ...[
          Variable(id.sourceId),
          Variable(id.localId),
        ],
      ];
      final local = await database
          .customSelect('$_tracks$filter', variables: variables)
          .get();
      final remote = await database
          .customSelect('$_remoteTracks$filter', variables: variables)
          .get();
      for (final track in [...local.map(_track), ...remote.map(_remoteTrack)]) {
        found[track.identity] = track;
      }
    }
    return [for (final key in ids) ?found[key]];
  }

  Future<Map<MediaIdentity, String>> localTrackPaths() async {
    final rows = await database.customSelect('''
      SELECT m.source_id,m.local_id,s.location $_scope AND s.kind!='ftp'
    ''').get();
    return {
      for (final row in rows)
        (
          sourceId: row.read<String>('source_id'),
          localId: row.read<String>('local_id'),
        ): p.normalize(
          p.joinAll([
            row.read<String>('location'),
            ...p.posix.split(row.read<String>('local_id')),
          ]),
        ),
    };
  }

  Future<QueryRow?> _localTrackRow(MediaIdentity id) async {
    if (_closed) return null;
    return database
        .customSelect(
          '$_tracks AND m.source_id=? AND m.local_id=?',
          variables: [Variable(id.sourceId), Variable(id.localId)],
        )
        .getSingleOrNull();
  }

  Future<String> _tagPath(MediaIdentity id, String location) async {
    if (!await _canReadSource(id.sourceId, location)) {
      throw const SourceFailure('媒体源不可用，请检查目录或挂载状态。');
    }
    final path = await _resolveFile(location, id.localId);
    if (path == null || !await File(path).exists()) {
      throw const SourceFailure('曲目文件不可用，请检查媒体源。');
    }
    return path;
  }

  Future<MusicPlaybackAsset?> playableTrack(
    MediaIdentity id, {
    ScanCancellation? cancellation,
  }) async {
    final row = await _localTrackRow(id);
    if (row == null) return _playableRemoteTrack(id, cancellation);
    final source = await sources.source(id.sourceId);
    if (source.kind == MediaSourceKind.ftp) {
      if (source.location != row.read<String>('location')) return null;
      final cover = row.readNullable<String>('artwork_ref');
      if (cover != null && !_artworkPaths.containsKey(cover)) {
        await _resolveArtwork(cover);
      }
      final credentials = await ftpCredentials(source);
      cancellation?.check();
      final file = FtpLocation.parse(source.location).file(id.localId);
      final entry = await ftpClient.stat(
        file,
        credentials,
        cancellation: cancellation,
      );
      if (entry == null || entry.directory) return null;
      final proxy = await FtpPlaybackProxy.open(
        file,
        credentials,
        entry.bytes,
        client: ftpClient,
      );
      if (cancellation?.isCancelled == true) {
        await proxy.close();
        cancellation!.check();
      }
      return MusicPlaybackAsset(proxy.uri.toString(), _track(row), ftp: proxy);
    }
    if (!p.equals(source.location, row.read<String>('location')) ||
        !await sources.isReachable(source)) {
      return null;
    }
    final path = await _resolveFile(source.location, id.localId);
    if (path == null || !await File(path).exists()) return null;
    final cover = row.readNullable<String>('artwork_ref');
    if (cover != null && !_artworkPaths.containsKey(cover)) {
      await _resolveArtwork(cover);
    }
    final allowEqualizer =
        source.kind != MediaSourceKind.mountedNas &&
        source.kind != MediaSourceKind.networkDevice &&
        !await windowsMusicPathIsRemote(path);
    return MusicPlaybackAsset(
      path,
      _track(row),
      allowEqualizer: allowEqualizer,
    );
  }

  Future<MusicPlaybackAsset?> _playableRemoteTrack(
    MediaIdentity identity,
    ScanCancellation? cancellation,
  ) async {
    final connect = connections;
    if (connect == null) return null;
    if (await _remoteRow(identity) == null) return null;
    cancellation?.check();
    final item = await sources.media(identity);
    if (item.type != 'music' || item.remote == null) return null;
    final sessionId = newEmbyIdentity();
    final resource = await connect().preparePlayback(
      item,
      playSessionId: sessionId,
      cancellation: cancellation,
    );
    cancellation?.check();
    final current = await _remoteRow(identity);
    if (current == null) return null;
    return MusicPlaybackAsset(
      resource.uri.toString(),
      _remoteTrack(current),
      remote: (item: item, sessionId: sessionId),
    );
  }

  Future<QueryRow?> _remoteRow(MediaIdentity identity) => database
      .customSelect(
        '$_remoteTracks AND m.source_id=? AND m.local_id=?',
        variables: [Variable(identity.sourceId), Variable(identity.localId)],
      )
      .getSingleOrNull();

  Future<void> reportRemote(
    MusicRemotePlayback remote,
    EmbyPlaybackPhase phase, {
    required Duration position,
    required Duration duration,
    required bool paused,
  }) async {
    await connections?.call().reportPlayback(
      remote.item,
      playSessionId: remote.sessionId,
      phase: phase,
      position: position,
      duration: duration,
      paused: paused,
    );
  }

  Future<String?> _resolveFile(String root, String localId) async {
    final path = p.normalize(p.joinAll([root, ...p.posix.split(localId)]));
    if (p.posix.isAbsolute(localId) || !p.isWithin(root, path)) return null;
    try {
      final target = await File(path).resolveSymbolicLinks();
      final canonicalRoot = await Directory(root).resolveSymbolicLinks();
      return p.isWithin(canonicalRoot, target) ? target : null;
    } on FileSystemException {
      return null;
    }
  }

  Future<bool> _canReadSource(String id, String location) async {
    try {
      final source = await sources.source(id);
      if (!source.kind.isFileSource || !p.equals(source.location, location)) {
        return false;
      }
      return await sources.isReachable(source);
    } on SourceFailure {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> recordStarted(MediaIdentity id, {bool remote = false}) async {
    if (_closed) return;
    await database.customStatement(
      '''
      INSERT INTO music_play_history(source_id,local_id,last_played_at,play_count)
      SELECT m.source_id,m.local_id,?,1 ${remote ? '$_remoteFrom $_remoteScope' : _scope}
      AND m.source_id=? AND m.local_id=?
      ON CONFLICT(source_id,local_id) DO UPDATE SET
        last_played_at=excluded.last_played_at,
        play_count=music_play_history.play_count+1
      ''',
      [DateTime.now().millisecondsSinceEpoch, id.sourceId, id.localId],
    );
    if (remote) {
      sources.traceChanged(sourceIds: [id.sourceId]);
    } else {
      _publish();
    }
  }

  Future<void> refreshTags(int revision) {
    if (_closed) return Future.value();
    _wantedRevision = revision;
    if (_refreshing != null) return _refreshing!;
    if (_readRevision == revision) return Future.value();
    return _refreshing = _refreshUntilCurrent().whenComplete(
      () => _refreshing = null,
    );
  }

  Future<void> _refreshUntilCurrent() async {
    while (!_closed && _readRevision != _wantedRevision) {
      final revision = _wantedRevision;
      await _readNewTags();
      _readRevision = revision;
    }
  }

  Future<void> _readNewTags() async {
    final stale = await database.customSelect('''
      SELECT m.source_id,m.local_id,m.modified,m.bytes,s.location,s.kind
      $_scope AND t.source_id IS NULL
    ''').get();
    final reachable = <String, Future<bool>>{};
    final accounts = <String, Future<FtpCredentials?>>{};
    var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
    var pendingUpdate = false;
    for (var offset = 0; offset < stale.length && !_closed; offset += 8) {
      final batch = <QueryRow>[];
      final paths = <String>[];
      final remoteTags = <QueryRow, MusicTags?>{};
      for (final row in stale.skip(offset).take(8)) {
        final id = row.read<String>('source_id');
        final root = row.read<String>('location');
        if (row.read<String>('kind') == MediaSourceKind.ftp.name) {
          try {
            final account = await accounts.putIfAbsent(id, () async {
              try {
                final source = await sources.source(id, includeCounts: false);
                return source.location == root
                    ? await ftpCredentials(source)
                    : null;
              } catch (_) {
                return null;
              }
            });
            if (account == null) continue;
            remoteTags[row] = await _ftpTags.read(
              FtpLocation.parse(root).file(row.read<String>('local_id')),
              account,
              row.read<int>('bytes'),
              _ftpTagToken,
            );
            batch.add(row);
          } catch (_) {
            // A failed probe can be retried after the next source scan.
          }
          continue;
        }
        if (!await reachable.putIfAbsent(id, () => _canReadSource(id, root))) {
          continue;
        }
        final path = await _resolveFile(root, row.read<String>('local_id'));
        if (path != null) {
          batch.add(row);
          paths.add(path);
        }
      }
      if (batch.isEmpty || _closed) continue;
      final local = paths.isEmpty
          ? const <MusicTags?>[]
          : await readMusicTags(paths);
      var next = 0;
      final tags = [
        for (final row in batch)
          remoteTags.containsKey(row) ? remoteTags[row] : local[next++],
      ];
      if (_closed) break;
      final artworkRefs = <String?>[];
      for (final tag in tags) {
        final cover = tag?.cover;
        String? reference;
        if (cover != null && !_closed) {
          try {
            reference = await _artwork.save(cover);
          } catch (_) {
            // Invalid or unavailable artwork must not hide the audio tags.
          }
        }
        artworkRefs.add(reference);
      }
      if (_closed) break;
      await database.transaction(() async {
        for (var i = 0; i < batch.length; i++) {
          final row = batch[i];
          final tag = tags[i];
          await database.customStatement(
            '''
            INSERT INTO music_track_tags
              (source_id,local_id,modified,bytes,title,artist,album,genre,track_number,year,duration_ms,artwork_ref)
            SELECT m.source_id,m.local_id,m.modified,m.bytes,?,?,?,?,?,?,?,?
            $_scope AND m.source_id=? AND m.local_id=? AND m.modified=? AND m.bytes=?
              AND s.location=?
            ON CONFLICT(source_id,local_id) DO UPDATE SET
              modified=excluded.modified,bytes=excluded.bytes,title=excluded.title,
              artist=excluded.artist,album=excluded.album,genre=excluded.genre,
              track_number=excluded.track_number,year=excluded.year,
              duration_ms=excluded.duration_ms,artwork_ref=excluded.artwork_ref
            ''',
            [
              tag?.title,
              tag?.artist,
              tag?.album,
              tag?.genre,
              tag?.trackNumber,
              tag?.year,
              tag?.durationMs,
              artworkRefs[i],
              row.read<String>('source_id'),
              row.read<String>('local_id'),
              row.read<int>('modified'),
              row.read<int>('bytes'),
              row.read<String>('location'),
            ],
          );
        }
      });
      pendingUpdate = true;
      final now = DateTime.now();
      if (now.difference(lastUpdate).inSeconds >= 1) {
        _publish();
        pendingUpdate = false;
        lastUpdate = now;
      }
    }
    if (pendingUpdate) _publish();
  }

  Future<void> _resolveArtwork(String reference) async {
    try {
      final file = await _artwork.file(reference);
      if (await file.exists()) _artworkPaths[reference] = file.path;
    } on Exception {
      // A missing cover never prevents opening the music page.
    }
  }

  MusicTrack _remoteTrack(QueryRow row) {
    final tags = RemoteMediaMetadata.fromJson(
      jsonDecode(row.read<String>('remote_metadata')) as Map<String, dynamic>,
    );
    final local = row.readNullable<int>('last_played_at');
    final localDate = local == null || local <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(local, isUtc: true);
    final traceEnabled = row.readNullable<String>('trace_mode') != 'disabled';
    final serverDate = traceEnabled ? tags.lastPlayedAt : null;
    final cleared = row.readNullable<int>('cleared_remote_at');
    final visibleServerDate =
        serverDate != null &&
            (cleared == null || serverDate.millisecondsSinceEpoch > cleared)
        ? serverDate
        : null;
    return MusicTrack(
      identity: (
        sourceId: row.read<String>('source_id'),
        localId: row.read<String>('local_id'),
      ),
      title: row.read<String>('title'),
      year: row.readNullable<int>('year'),
      artist: tags.artist,
      album: tags.album,
      genre: tags.genres.firstOrNull,
      trackNumber: tags.trackNumber,
      duration: tags.durationMs == null
          ? null
          : Duration(milliseconds: tags.durationMs!),
      lastPlayedAt:
          localDate == null || visibleServerDate?.isAfter(localDate) == true
          ? visibleServerDate
          : localDate,
      listeningPosition:
          traceEnabled && (cleared == null || visibleServerDate != null)
          ? Duration(milliseconds: tags.positionMs)
          : Duration.zero,
      playCount: row.readNullable<int>('play_count') ?? 0,
      remoteArtworkId: row.readNullable<String>('poster_path'),
      artworkRevision: row.readNullable<int>('last_scan') ?? 0,
      remote: true,
      favorite: tags.favorite,
      addedAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('added_at')),
    );
  }

  MusicTrack _track(QueryRow row) {
    final duration = row.readNullable<int>('duration_ms');
    final lastPlayed = row.readNullable<int>('last_played_at');
    return MusicTrack(
      identity: (
        sourceId: row.read<String>('source_id'),
        localId: row.read<String>('local_id'),
      ),
      title: row.read<String>('title'),
      artist: row.readNullable<String>('artist'),
      album: row.readNullable<String>('album'),
      genre: row.readNullable<String>('genre'),
      trackNumber: row.readNullable<int>('track_number'),
      year: row.readNullable<int>('year'),
      duration: duration == null ? null : Duration(milliseconds: duration),
      lastPlayedAt: lastPlayed == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastPlayed, isUtc: true),
      playCount: row.readNullable<int>('play_count') ?? 0,
      artworkPath: _artworkPaths[row.readNullable<String>('artwork_ref')],
      hasEmbeddedArtwork:
          row.readNullable<String>('embedded_artwork_ref') != null,
      metadataProvider: row.readNullable<String>('metadata_provider'),
      networkFile: row.read<String>('kind') == MediaSourceKind.ftp.name,
      favorite: row.readNullable<int>('favorite') == 1,
      addedAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('added_at')),
    );
  }

  void _publish() {
    if (!_closed) _changes.add(++_revision);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _ftpTagToken.cancel();
    await _changes.close();
    // In-flight file parsing runs in a worker. It checks _closed before the
    // next database write, and LibraryDatabase waits for open transactions.
  }
}
