import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/source_providers.dart';
import '../domain/home_snapshot.dart';

/// One playable piece of a movie work. Split movies expose CD1/CD2/Pt1/Pt2 as
/// ordered parts of the same work instead of separate movie pages.
class IosMoviePiece {
  const IosMoviePiece({
    required this.item,
    required this.ordinal,
    required this.label,
  });

  final IndexedMedia item;
  final int ordinal;
  final String label;

  String get key => item.identity.localId;
}

/// Canonical movie work. A regular movie has one piece; a split movie has
/// multiple ordered pieces and still uses one work detail page.
class IosMovieWork {
  const IosMovieWork({
    required this.root,
    required this.title,
    required this.pieces,
  });

  final IndexedMedia root;
  final String title;
  final List<IosMoviePiece> pieces;

  bool get isMultiPart => pieces.length > 1;

  factory IosMovieWork.single(IndexedMedia item) => IosMovieWork(
    root: item,
    title: item.title,
    pieces: [IosMoviePiece(item: item, ordinal: 1, label: '')],
  );
}

class IosMoviePartTitle {
  const IosMoviePartTitle({
    required this.displayBase,
    required this.normalizedBase,
    required this.label,
    required this.ordinal,
  });

  final String displayBase, normalizedBase, label;
  final int ordinal;
}

const _englishPartNumbers = <String, int>{
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
};

final _latinPartPattern = RegExp(
  r'^(.*?)[\s._\-]*[\(\[（【]?\s*(cd|disc|disk|part|pt)\.?\s*([0-9]{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)\s*[\)\]）】]?$',
  caseSensitive: false,
  dotAll: true,
);

final _chinesePositionPattern = RegExp(
  r'^(.*?)[\s._\-]*[\(\[（【]?\s*([上中下])(?:部|集|卷|篇|半)?\s*[\)\]）】]?$',
  dotAll: true,
);

final _chineseOrdinalPattern = RegExp(
  r'^(.*?)[\s._\-]*第\s*([0-9一二三四五六七八九十两]+)\s*(部|卷|篇|部分)$',
  dotAll: true,
);

String _cleanBaseTitle(String value) {
  var text = value.trim();
  text = text.replaceAll(RegExp(r'[\s._\-–—]+$'), '');
  text = text.replaceAll(RegExp(r'[\(\[（【]+$'), '');
  return text.trim();
}

String _normalizeBaseTitle(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[_\-.]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

int? _chineseNumber(String raw) {
  final digits = raw.split('');
  final map = <String, int>{
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  if (digits.length == 1) {
    final d = int.tryParse(digits.first);
    if (d != null) return d;
    if (digits.first == '十') return 10;
    return map[digits.first];
  }
  if (digits.contains('十')) {
    final index = digits.indexOf('十');
    final tens = index == 0 ? 1 : int.tryParse(digits[0]) ?? map[digits[0]];
    if (tens == null) return null;
    if (index == digits.length - 1) return tens * 10;
    final unitRaw = digits.sublist(index + 1).join();
    final units = int.tryParse(unitRaw) ?? map[unitRaw];
    if (units == null) return null;
    return tens * 10 + units;
  }
  final value = int.tryParse(raw);
  return value;
}

/// Parses common split-movie suffixes (CD1/CD2, Pt1/Pt2, Part 1/2, 上/下,
/// 第1部) while leaving ordinary movie titles untouched.
IosMoviePartTitle? parseIosMoviePartTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;

  final latin = _latinPartPattern.firstMatch(trimmed);
  if (latin != null) {
    final base = _cleanBaseTitle(latin.group(1) ?? '');
    final normalized = _normalizeBaseTitle(base);
    if (normalized.isEmpty) return null;
    final kind = (latin.group(2) ?? '').toLowerCase();
    final rawNumber = (latin.group(3) ?? '').toLowerCase();
    final ordinal = int.tryParse(rawNumber) ?? _englishPartNumbers[rawNumber];
    if (ordinal == null || ordinal <= 0) return null;
    final label = switch (kind) {
      'cd' || 'disc' || 'disk' => 'CD$ordinal',
      'pt' => 'Pt$ordinal',
      _ => 'Part $ordinal',
    };
    return IosMoviePartTitle(
      displayBase: base,
      normalizedBase: normalized,
      label: label,
      ordinal: ordinal,
    );
  }

  final position = _chinesePositionPattern.firstMatch(trimmed);
  if (position != null) {
    final base = _cleanBaseTitle(position.group(1) ?? '');
    final normalized = _normalizeBaseTitle(base);
    if (normalized.isEmpty) return null;
    final mark = position.group(2)!;
    return IosMoviePartTitle(
      displayBase: base,
      normalizedBase: normalized,
      label: mark,
      ordinal: switch (mark) {
        '上' => 1,
        '中' => 2,
        _ => 3,
      },
    );
  }

  final chineseOrdinal = _chineseOrdinalPattern.firstMatch(trimmed);
  if (chineseOrdinal != null) {
    final base = _cleanBaseTitle(chineseOrdinal.group(1) ?? '');
    final normalized = _normalizeBaseTitle(base);
    if (normalized.isEmpty) return null;
    final ordinal = _chineseNumber(chineseOrdinal.group(2)!);
    if (ordinal == null || ordinal <= 0) return null;
    return IosMoviePartTitle(
      displayBase: base,
      normalizedBase: normalized,
      label: '第$ordinal${chineseOrdinal.group(3)}',
      ordinal: ordinal,
    );
  }
  return null;
}

bool _sameWorkCandidate(
  IosMoviePartTitle entryMatch,
  IndexedMedia entry,
  IndexedMedia candidate,
) {
  final candidateMatch = parseIosMoviePartTitle(candidate.title);
  if (candidateMatch == null) return false;
  if (candidateMatch.normalizedBase != entryMatch.normalizedBase) return false;
  if (entry.year != null &&
      candidate.year != null &&
      entry.year != candidate.year) {
    return false;
  }
  final a = entry.remote?.tmdbId;
  final b = candidate.remote?.tmdbId;
  if (a != null && b != null && a != b) return false;
  return true;
}

/// Builds one grouped work from indexed movie items. Returns null when the
/// entry is not a split part, no matching sibling exists, or part numbers are
/// ambiguous — ordinary movies stay untouched.
IosMovieWork? buildIosMovieWork(
  IndexedMedia entry,
  Iterable<IndexedMedia> candidates,
) {
  if (entry.type != 'movie' || entry.isSeries) return null;
  final entryMatch = parseIosMoviePartTitle(entry.title);
  if (entryMatch == null) return null;

  final piecesByOrdinal = <int, IndexedMedia>{};
  piecesByOrdinal[entryMatch.ordinal] = entry;
  for (final candidate in candidates) {
    if (candidate.identity == entry.identity ||
        candidate.type != 'movie' ||
        candidate.isSeries) {
      continue;
    }
    if (!_sameWorkCandidate(entryMatch, entry, candidate)) continue;
    final parsed = parseIosMoviePartTitle(candidate.title)!;
    // Duplicate part numbers are ambiguous; never merge them silently.
    if (piecesByOrdinal.containsKey(parsed.ordinal)) return null;
    piecesByOrdinal[parsed.ordinal] = candidate;
  }
  if (piecesByOrdinal.length < 2) return null;

  final ordered = piecesByOrdinal.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  // Only group when the observed suffix numbers are unambiguous and unique.
  final pieces = <IosMoviePiece>[];
  for (final entryPair in ordered) {
    final item = entryPair.value;
    final parsed = parseIosMoviePartTitle(item.title);
    if (parsed == null) return null;
    pieces.add(
      IosMoviePiece(item: item, ordinal: parsed.ordinal, label: parsed.label),
    );
  }
  final root = pieces.first.item;
  final displayTitle =
      parseIosMoviePartTitle(root.title)?.displayBase ?? entryMatch.displayBase;
  return IosMovieWork(
    root: root,
    title: displayTitle,
    pieces: List.unmodifiable(pieces),
  );
}

/// Resolves one grouped movie work from the local index. Missing index or
/// parsing failures return null so the page keeps the single-movie fallback.
final iosMovieGroupProvider = FutureProvider.autoDispose
    .family<IosMovieWork?, MediaIdentity>((ref, identity) async {
      try {
        final repository = ref.watch(sourceRepositoryProvider);
        final entry = await repository.media(identity);
        if (entry.type != 'movie' || entry.isSeries) return null;
        if (parseIosMoviePartTitle(entry.title) == null) return null;
        final candidates = await repository.topLevelMovies(identity.sourceId);
        return buildIosMovieWork(entry, candidates);
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

/// Collapses split-movie cards within one list to a single representative card.
/// Cards are matched per source using the same year/TMDB compatibility rules
/// as the work detail page; ordinary movies and ambiguous duplicates pass
/// through untouched.
List<HomeVideo> dedupeIosMovieWorkCards(Iterable<HomeVideo> videos) {
  final list = videos.toList(growable: false);
  if (list.length < 2) return list;
  final canonical = <MediaIdentity, MediaIdentity>{};
  for (final video in list) {
    final item = video.item;
    if (item.type != 'movie' || item.isSeries) continue;
    if (parseIosMoviePartTitle(item.title) == null) continue;
    final siblings = [
      for (final other in list)
        if (other.item.identity.sourceId == item.identity.sourceId) other.item,
    ];
    final work = buildIosMovieWork(item, siblings);
    canonical[item.identity] = work?.root.identity ?? item.identity;
  }
  final byIdentity = <MediaIdentity, HomeVideo>{};
  for (final video in list) {
    byIdentity.putIfAbsent(video.item.identity, () => video);
  }
  final emitted = <MediaIdentity>{};
  final result = <HomeVideo>[];
  for (final video in list) {
    final key = canonical[video.item.identity] ?? video.item.identity;
    if (!emitted.add(key)) continue;
    result.add(byIdentity[key] ?? video);
  }
  return result;
}
