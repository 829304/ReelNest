import '../platform/title_collation.dart';
import 'media_source.dart';

int compareEpisodeNumbers(IndexedMedia a, IndexedMedia b) {
  final season = (a.seasonNumber ?? 0).compareTo(b.seasonNumber ?? 0);
  return season != 0
      ? season
      : (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0);
}

final _systemCompare = systemTitleComparator();

int libraryTitleCompare(String a, String b) {
  if (a == b) return 0;
  final compare = _systemCompare;
  if (compare != null) return compare(a, b);
  return compareNaturalTitleParts(naturalTitleParts(a), naturalTitleParts(b));
}

/// Scope the parsed titles or native strings to a single bulk sort.
Comparator<String> libraryTitleSorter() {
  final compare = systemTitleComparator(cacheTitles: true);
  if (compare != null) return compare;
  final parts = <String, List<NaturalTitlePart>>{};
  return (a, b) {
    if (a == b) return 0;
    return compareNaturalTitleParts(
      parts.putIfAbsent(a, () => naturalTitleParts(a)),
      parts.putIfAbsent(b, () => naturalTitleParts(b)),
    );
  };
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
