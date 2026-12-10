import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import 'music_library.dart';

List<MediaIdentity> matchMusicM3u(
  String content,
  String directory,
  Map<MediaIdentity, String> paths,
) {
  final byPath = <String, List<MediaIdentity>>{};
  final byName = <String, List<MediaIdentity>>{};
  String key(String value) =>
      p.style == p.Style.windows ? value.toLowerCase() : value;
  for (final entry in paths.entries) {
    (byPath[key(p.normalize(entry.value))] ??= []).add(entry.key);
    (byName[key(p.basename(entry.value))] ??= []).add(entry.key);
  }
  final songs = <MediaIdentity>{};
  for (final raw in content.split(RegExp(r'\r?\n'))) {
    var line = raw.replaceFirst('\uFEFF', '').trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('file:')) {
      try {
        line = Uri.parse(line).toFilePath();
      } on FormatException {
        continue;
      } on UnsupportedError {
        continue;
      }
    } else if (line.contains('://')) {
      continue;
    }
    final full = p.normalize(
      p.isAbsolute(line) ? line : p.join(directory, line),
    );
    final matches = byPath[key(full)] ?? byName[key(p.basename(line))];
    if (matches?.length == 1) songs.add(matches!.single);
  }
  return songs.toList();
}

String exportMusicM3u(
  List<MusicTrack> tracks,
  Map<MediaIdentity, String> paths,
) {
  final buffer = StringBuffer('#EXTM3U\n');
  final newlines = RegExp(r'[\r\n]');
  for (final track in tracks) {
    final path = paths[track.identity];
    if (path == null || path.contains(newlines)) continue;
    final label = '${track.displayArtist} - ${track.title}'.replaceAll(
      newlines,
      ' ',
    );
    buffer.writeln('#EXTINF:${track.duration?.inSeconds ?? -1},$label');
    buffer.writeln(path);
  }
  return buffer.toString();
}
