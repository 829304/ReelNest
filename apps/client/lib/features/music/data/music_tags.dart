import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

typedef MusicTags = ({
  String? title,
  String? artist,
  String? album,
  String? genre,
  int? trackNumber,
  int? year,
  int? durationMs,
  Uint8List? cover,
});

Future<List<MusicTags?>> readMusicTags(
  List<String> paths, {
  bool includeDuration = true,
}) => Isolate.run(
  () => paths.map((path) => _read(path, includeDuration)).toList(),
);

Future<String?> readEmbeddedMusicLyrics(String path) => Isolate.run(() {
  try {
    return _text(readMetadata(File(path)).lyrics);
  } catch (_) {
    return null;
  }
});

MusicTags? _read(String path, bool includeDuration) {
  try {
    final tags = readMetadata(File(path), getImage: true);
    Picture? artwork;
    for (final picture in tags.pictures) {
      if (picture.bytes.isEmpty || picture.bytes.length > 8 * 1024 * 1024) {
        continue;
      }
      artwork ??= picture;
      if (picture.pictureType == PictureType.coverFront) {
        artwork = picture;
        break;
      }
    }
    return (
      title: _text(tags.title),
      artist: _text(tags.artist),
      album: _text(tags.album),
      genre: _text(tags.genres.firstOrNull),
      trackNumber: _positive(tags.trackNumber),
      year: _positive(tags.year?.year),
      durationMs: includeDuration
          ? _positive(tags.duration?.inMilliseconds)
          : null,
      cover: artwork?.bytes,
    );
  } catch (_) {
    // A malformed or unsupported file can still be opened by mpv.
    return null;
  }
}

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

int? _positive(int? value) => value != null && value > 0 ? value : null;
