import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../player/mpv_video_frame_preview.dart';
import '../../../player/playback_diagnostics.dart';
import '../../metadata/data/metadata_history_repository.dart';
import '../../metadata/data/tmdb_artwork_store.dart';
import '../../metadata/domain/metadata_history.dart';
import '../../playback/domain/video_frame_preview.dart';
import '../data/source_repository.dart';
import '../data/url_video_repository.dart';
import '../data/custom_artwork_importer.dart';

enum UrlCoverResult { updated, superseded, cancelled }

typedef _CoverTicket = ({
  MediaIdentity identity,
  String url,
  String? previous,
  String owner,
});

/// Original automatic cover extraction, queued independently of URL saves.
/// The dedicated decoder never opens a player window or alters playback.
class UrlVideoCoverService {
  UrlVideoCoverService({
    required this.sources,
    TmdbArtworkStore? artwork,
    Future<Uint8List?> Function(VideoPreviewResource, VideoPreviewCancellation)?
    generate,
    Future<Uint8List> Function(String, VideoPreviewCancellation)? importImage,
  }) : artwork =
           artwork ??
           TmdbArtworkStore(maxBytes: CustomArtworkImporter.maxBytes),
       generate = generate ?? _generate,
       importImage = importImage ?? CustomArtworkImporter().read;
  final SourceRepository sources;
  final TmdbArtworkStore artwork;
  final Future<Uint8List?> Function(
    VideoPreviewResource,
    VideoPreviewCancellation,
  )
  generate;
  final Future<Uint8List> Function(String, VideoPreviewCancellation)
  importImage;
  Future<void> _pending = Future.value();
  Future<void> get idle => _pending;
  int _queued = 0;
  bool _closed = false;
  final _tokens = <VideoPreviewCancellation>{};
  final _work = <Future<UrlCoverResult>>{};
  static Future<Uint8List?> _generate(
    VideoPreviewResource resource,
    VideoPreviewCancellation token,
  ) async {
    // Same 20% sample as ThumbnailGenerator, with dark-frame fallback samples.
    for (final ratio in [.2, .15, .2, .3]) {
      if (token.isCancelled) return null;
      final bytes = await generateMpvVideoPreview(
        resource,
        Duration.zero,
        token,
        coverRatio: ratio,
      );
      if (bytes != null) return bytes;
    }
    return null;
  }

  void enqueue(List<MediaIdentity> identities) {
    if (_closed) return;
    for (final id in identities) {
      _queued++;
      _pending = _pending
          .then((_) async {
            try {
              await _start(id, automatic: true);
            } catch (_) {
              _diagnose();
            } finally {
              _queued--;
            }
          })
          .catchError((Object _, StackTrace stack) {
            _diagnose();
          });
    }
  }

  void _diagnose() {
    if (!_closed) {
      PlaybackDiagnostics().begin().event(
        'url_cover_failed',
        code: 'extraction_failed',
      );
    }
  }

  Future<UrlCoverResult> capture(MediaIdentity identity) => _start(identity);
  Future<UrlCoverResult> importFile(MediaIdentity identity, String path) =>
      _start(identity, path: path);

  Future<UrlCoverResult> _start(
    MediaIdentity identity, {
    String? path,
    bool automatic = false,
  }) {
    if (_closed) return Future.value(UrlCoverResult.cancelled);
    final future = _perform(identity, path: path, automatic: automatic);
    _work.add(future);
    // Attach both handlers without creating an unhandled failed cleanup Future.
    unawaited(
      future.then<void>(
        (_) {
          _work.remove(future);
        },
        onError: (Object _, StackTrace _) {
          _work.remove(future);
        },
      ),
    );
    return future;
  }

  Future<_CoverTicket?> _begin(MediaIdentity identity, bool automatic) =>
      sources.database.transaction(() async {
        sources.requireMutationAllowed(identity.sourceId);
        final url = await UrlVideoRepository(sources).location(identity);
        final before = await sources.media(identity);
        final rows = await sources.database
            .customSelect(
              'SELECT manual FROM url_video_artwork_operations WHERE source_id=? AND local_id=?',
              variables: [
                Variable(identity.sourceId),
                Variable(identity.localId),
              ],
            )
            .getSingleOrNull();
        // Automatic work queued before a manual choice must not start over it.
        if (automatic &&
            (before.posterPath != null || rows?.read<int>('manual') == 1)) {
          return null;
        }
        final owner = List.generate(
          16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        await sources.database.customStatement(
          '''
      INSERT INTO url_video_artwork_operations VALUES(?,?,?,?)
      ON CONFLICT(source_id,local_id) DO UPDATE SET owner=excluded.owner,manual=excluded.manual''',
          [identity.sourceId, identity.localId, owner, automatic ? 0 : 1],
        );
        return (
          identity: identity,
          url: url,
          previous: before.posterPath,
          owner: owner,
        );
      });

  Future<UrlCoverResult> _perform(
    MediaIdentity identity, {
    String? path,
    required bool automatic,
  }) async {
    final token = VideoPreviewCancellation();
    _tokens.add(token);
    try {
      final ticket = await _begin(identity, automatic);
      if (_closed || token.isCancelled) return UrlCoverResult.cancelled;
      if (ticket == null) return UrlCoverResult.superseded;
      final bytes = path == null
          ? await generate(
              VideoPreviewResource(identity: identity, location: ticket.url),
              token,
            )
          : await importImage(path, token);
      if (_closed) return UrlCoverResult.cancelled;
      // Preview's internal deadline also cancels this token. That is a failed
      // user operation, not an explicit application shutdown/cancellation.
      if (token.isCancelled) throw const SourceFailure('封面处理超时，请稍后重试。');
      if (bytes == null) throw const SourceFailure('封面截取失败，无法从该视频读取画面。');
      final reference = await artwork.save(bytes);
      if (_closed || token.isCancelled) return UrlCoverResult.cancelled;
      final applied = await sources.database.transaction(() async {
        sources.requireMutationAllowed(identity.sourceId);
        final owner = await sources.database
            .customSelect(
              'SELECT owner FROM url_video_artwork_operations WHERE source_id=? AND local_id=?',
              variables: [
                Variable(identity.sourceId),
                Variable(identity.localId),
              ],
            )
            .getSingleOrNull();
        if (owner?.read<String>('owner') != ticket.owner ||
            _closed ||
            token.isCancelled) {
          return false;
        }
        final item = await sources.media(identity);
        if (await UrlVideoRepository(sources).location(identity) !=
                ticket.url ||
            item.posterPath != ticket.previous) {
          return false;
        }
        final history = MetadataHistoryRepository(sources);
        final before = automatic
            ? null
            : await history.snapshot(identity, MetadataHistoryTarget.url);
        await sources.database.customStatement(
          'UPDATE media SET poster_path=? WHERE source_id=? AND local_id=?',
          [reference, identity.sourceId, identity.localId],
        );
        if (before != null) {
          await history.record(identity, MetadataCorrectionOrigin.manual, [
            before,
          ]);
        }
        return true;
      });
      if (applied && !_closed) {
        sources.traceChanged(sourceIds: [identity.sourceId]);
      }
      return applied ? UrlCoverResult.updated : UrlCoverResult.superseded;
    } on SourceFailure {
      if (_closed) return UrlCoverResult.cancelled;
      rethrow;
    } catch (_) {
      if (_closed) return UrlCoverResult.cancelled;
      throw SourceFailure(
        path == null ? '封面截取失败，请稍后重试。' : '封面导入失败，请检查文件读取权限和存储空间。',
      );
    } finally {
      _tokens.remove(token);
    }
  }

  Future<void> dispose() async {
    _closed = true;
    for (final token in _tokens) {
      token.cancel();
    }
    if (_work.isEmpty && _queued == 0) return;
    await _pending;
    if (_work.isNotEmpty) {
      await Future.wait(
        _work.toList().map((f) async {
          try {
            await f;
          } catch (_) {}
        }),
      );
    }
  }
}
