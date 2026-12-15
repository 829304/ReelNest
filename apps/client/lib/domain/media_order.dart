import 'media_source.dart';

int compareEpisodeNumbers(IndexedMedia a, IndexedMedia b) {
  final season = (a.seasonNumber ?? 0).compareTo(b.seasonNumber ?? 0);
  return season != 0
      ? season
      : (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0);
}

/// Numeric title segments follow localizedStandardCompare. Locale-specific
/// collation is a platform parity check, not a server sort request.
int libraryTitleCompare(String a, String b) {
  if (a == b) return 0;
  return compareNaturalTitleParts(naturalTitleParts(a), naturalTitleParts(b));
}

typedef NaturalTitlePart = ({String text, BigInt? number});
final _titleSegments = RegExp(r'(\d+)|\D+');

List<NaturalTitlePart> naturalTitleParts(String title) => [
  for (final match in _titleSegments.allMatches(title.toLowerCase()))
    (
      text: match[0]!,
      number: match[1] == null ? null : BigInt.parse(match[1]!),
    ),
];

int compareNaturalTitleParts(
  List<NaturalTitlePart> left,
  List<NaturalTitlePart> right,
) {
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i].number, y = right[i].number;
    final result = x != null && y != null
        ? x.compareTo(y)
        : left[i].text.compareTo(right[i].text);
    if (result != 0) return result;
  }
  return left.length.compareTo(right.length);
}
