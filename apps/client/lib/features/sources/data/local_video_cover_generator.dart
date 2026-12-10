import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_scan.dart';
import '../../../player/mpv_video_frame_preview.dart';
import '../../../sources/filesystem/media_file_policy.dart';
import '../../../storage/library_database.dart';
import '../../metadata/data/tmdb_artwork_store.dart';
import '../../playback/domain/video_frame_preview.dart';
import '../../settings/data/local_cover_settings_store.dart';
import '../../settings/domain/local_cover_settings.dart';
import 'default_local_cover.dart';

typedef LocalCoverScanEvent = ({SourceScanEvent event, String? cover});
typedef LocalCoverRenderer = Future<Uint8List?> Function(
  ScanFileProcessed file,
  LocalCoverSettings settings,
  VideoPreviewCancellation token,
);

class LocalVideoCoverGenerator {
  LocalVideoCoverGenerator(
    this.database, {
    TmdbArtworkStore? artwork,
    LocalCoverRenderer? render,
  }) : artwork = artwork ?? TmdbArtworkStore(),
       render = render ?? _render;

  final LibraryDatabase database;
  final TmdbArtworkStore artwork;
  final LocalCoverRenderer render;

  Future<LocalCoverSettings> readSettings() =>
      LocalCoverSettingsStore(database).read();

  bool supports(MediaSource source) =>
      source.kind.isFileSource &&
      source.mediaType != SourceMediaType.music &&
      source.mediaType != SourceMediaType.photo &&
      source.mediaType != SourceMediaType.privateCollection;

  /// Bounded ordered lookahead. An early exit always drains the decoder
  /// work so a closing database cannot be reached by an old scan.
  Stream<LocalCoverScanEvent> enrich(
    Stream<SourceScanEvent> events,
    MediaSource source,
    LocalCoverSettings settings,
    ScanCancellation scan,
  ) async* {
    final pending = Queue<Future<LocalCoverScanEvent>>();
    final stopped = ScanCancellation();
    final removeListener = scan.listen(stopped.cancel);
    try {
      await for (final event in events) {
        scan.check();
        if (event is ScanFileProcessed) {
          pending.addLast(_prepare(source, event, settings, stopped));
          if (pending.length >= settings.concurrency) {
            yield await pending.removeFirst();
          }
        } else {
          while (pending.isNotEmpty) {
            yield await pending.removeFirst();
          }
          yield (event: event, cover: null);
        }
      }
      while (pending.isNotEmpty) {
        yield await pending.removeFirst();
      }
    } finally {
      stopped.cancel();
      removeListener();
      await Future.wait(pending);
    }
  }

  Future<LocalCoverScanEvent> _prepare(
    MediaSource source,
    ScanFileProcessed event,
    LocalCoverSettings settings,
    ScanCancellation stopped,
  ) async {
    final item = event.item;
    if (stopped.isCancelled ||
        event.error != null ||
        item == null ||
        item.type == 'photo' ||
        item.type == 'music' ||
        item.type == 'private' ||
        item.type == 'privateCollection' ||
        item.posterPath != null ||
        !MediaFilePolicy.isVideo(event.path)) {
      return (event: event, cover: null);
    }
    final token = VideoPreviewCancellation();
    // A decoder timeout belongs to one file, not the rest of this scan.
    // The scan token is checked by the queue and propagated to this job.
    try {
      final original = await database
          .customSelect(
            'SELECT poster_path FROM media WHERE source_id=? AND local_id=?',
            variables: [
              Variable(item.identity.sourceId),
              Variable(item.identity.localId),
            ],
          )
          .getSingleOrNull();
      final previous = original?.readNullable<String>('poster_path');
      if (stopped.isCancelled ||
          (previous != null && !TmdbArtworkStore.isLocalCover(previous))) {
        return (event: event, cover: null);
      }
      final path = p.normalize(event.path);
      final file = File(path);
      if (!p.isWithin(source.location, path) ||
          !p.equals(await file.resolveSymbolicLinks(), path) ||
          !await _unchanged(file, item)) {
        return (event: event, cover: null);
      }
      final key = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                'local-cover-v1',
                source.id,
                item.identity.localId,
                item.bytes,
                item.modified.millisecondsSinceEpoch,
                item.title,
                item.type,
                settings.mode.name,
                if (settings.mode == LocalCoverMode.videoFrame) ...[
                  settings.capturePercent,
                  settings.avoidBlackFrames,
                ],
              ]),
            ),
          )
          .toString();
      final reference = TmdbArtworkStore.localCoverReference(key);
      final cached = await artwork.file(reference);
      if (await cached.exists() && await cached.length() > 0) {
        return (event: event, cover: reference);
      }
      if (stopped.isCancelled) return (event: event, cover: null);
      final detach = stopped.listen(token.cancel);
      Uint8List? bytes;
      try {
        bytes = await render(event, settings, token);
      } finally {
        detach();
      }
      if (stopped.isCancelled ||
          bytes == null ||
          !await _unchanged(file, item)) {
        return (event: event, cover: null);
      }
      final cover = await artwork.saveLocalCover(key, bytes);
      return (event: event, cover: stopped.isCancelled ? null : cover);
    } catch (_) {
      // Artwork failures must not mark a healthy file or scan as missing.
      return (event: event, cover: null);
    }
  }

  static Future<bool> _unchanged(File file, IndexedMedia item) async {
    final stat = await file.stat();
    return stat.type == FileSystemEntityType.file &&
        stat.size == item.bytes &&
        stat.modified.millisecondsSinceEpoch ==
            item.modified.millisecondsSinceEpoch;
  }

  static Future<Uint8List?> _render(
    ScanFileProcessed event,
    LocalCoverSettings settings,
    VideoPreviewCancellation token,
  ) async {
    final item = event.item!;
    final resource = VideoPreviewResource(
      identity: item.identity,
      location: event.path,
    );
    if (settings.mode == LocalCoverMode.generatedDefault) {
      double? aspect;
      await generateMpvVideoPreview(
        resource,
        Duration.zero,
        token,
        localCover: true,
        onAspect: (value) => aspect = value,
      );
      final episode = item.type == 'episode' ? item.episodeNumber : null;
      return drawDefaultLocalCover(
        title: episode == null ? item.title : '${item.title} E$episode',
        category: SourceMediaType.fromStorage(item.type).label,
        aspect: aspect,
      );
    }
    final ratios = {
      settings.capturePercent / 100,
      if (settings.avoidBlackFrames) ...[.15, .2, .3],
    };
    for (final ratio in ratios) {
      if (token.isCancelled) return null;
      final result = await generateMpvVideoPreview(
        resource,
        Duration.zero,
        token,
        coverRatio: ratio,
        localCover: true,
        avoidBlackFrames: settings.avoidBlackFrames,
      );
      if (result != null) return result;
    }
    return null;
  }
}
