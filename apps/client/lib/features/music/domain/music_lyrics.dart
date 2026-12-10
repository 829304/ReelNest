typedef MusicLyricLine = ({Duration? start, String text});

List<MusicLyricLine> parseMusicLyrics(String input) {
  final stamp = RegExp(r'\[(\d{1,4}):(\d{2})(?:[.:](\d{1,3}))?\]');
  final offset = RegExp(r'\[offset:([+-]?\d+)\]', caseSensitive: false);
  final shift = int.tryParse(offset.firstMatch(input)?.group(1) ?? '') ?? 0;
  final meta = RegExp(r'^\[[a-z]+:.*\]$', caseSensitive: false);
  final timed = <MusicLyricLine>[];
  final plain = <MusicLyricLine>[];
  for (final raw in input.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final matches = stamp.allMatches(line).toList();
    if (matches.isEmpty) {
      if (!meta.hasMatch(line)) plain.add((start: null, text: line));
      continue;
    }
    final text = line.substring(matches.last.end).trim();
    for (final match in matches) {
      final minutes = int.parse(match[1]!);
      final seconds = int.parse(match[2]!);
      if (seconds >= 60) continue;
      final fraction = int.parse((match[3] ?? '').padRight(3, '0'));
      final time = (minutes * 60 + seconds) * 1000 + fraction + shift;
      timed.add((
        start: Duration(milliseconds: time < 0 ? 0 : time),
        text: text,
      ));
    }
  }
  if (timed.isEmpty) return plain;
  timed.sort((a, b) => a.start!.compareTo(b.start!));
  return [
    for (var i = 0; i < timed.length; i++)
      if (i == 0 || timed[i - 1].start != timed[i].start)
        (
          start: timed[i].start,
          text: timed
              .skip(i)
              .takeWhile((line) => line.start == timed[i].start)
              .map((line) => line.text)
              .where((s) => s.isNotEmpty)
              .join('\n'),
        ),
  ];
}
