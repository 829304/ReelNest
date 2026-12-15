import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../player/video_engine.dart';
import '../../../storage/runtime_storage_paths.dart';

/// Subtitle files and in-flight server work for one serialized video session.
class PlaybackSubtitleFiles {
  final serverPaths = <String, String>{};
  final onlinePaths = <String, String>{};
  Directory? _subtitleDirectory;
  ScanCancellation? _subtitleCancellation;

  void cancelServerRequest() => _subtitleCancellation?.cancel();

  String? selectedExternal(VideoEngine engine) {
    final tracks = engine.tracks;
    return tracks.subtitles
        .where((track) => track.id == tracks.subtitleId)
        .firstOrNull
        ?.externalFilename;
  }

  Future<String> temporaryPath(String filename) async {
    final root = await RuntimeStoragePaths.current.temporary();
    await root.create(recursive: true);
    final directory = _subtitleDirectory ??= await root.createTemp(
      'reelnest-subtitles-',
    );
    return p.join(directory.path, filename);
  }

  Future<void> loadExternal(
    VideoEngine current,
    String path, {
    bool replace = false,
  }) async {
    final existing = replace
        ? null
        : current.tracks.subtitles
              .where(
                (track) =>
                    track.externalFilename != null &&
                    p.equals(track.externalFilename!, path),
              )
              .firstOrNull;
    if (existing == null) {
      await current.addSubtitle(path);
    } else {
      await current.selectSubtitle(existing.id);
    }
  }

  Future<T> runServerRequest<T>(
    Future<T> Function(ScanCancellation) work,
  ) async {
    final token = _subtitleCancellation = ScanCancellation();
    try {
      return await awaitWithCancellation(token, () => work(token)).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          token.cancel();
          throw const SourceFailure('服务器字幕读取超时，请重试。');
        },
      );
    } finally {
      if (identical(_subtitleCancellation, token)) _subtitleCancellation = null;
    }
  }

  Future<void> release() async {
    final directory = _subtitleDirectory;
    _subtitleDirectory = null;
    serverPaths.clear();
    onlinePaths.clear();
    if (directory != null &&
        p.isWithin(
          p.normalize(
            (await RuntimeStoragePaths.current.temporary()).absolute.path,
          ),
          p.normalize(directory.absolute.path),
        ) &&
        p.basename(directory.path).startsWith('reelnest-subtitles-')) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        // An OS-held temporary file must not prevent closing the decoder.
      }
    }
  }
}
