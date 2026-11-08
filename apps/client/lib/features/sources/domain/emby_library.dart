import 'package:lpinyin/lpinyin.dart';

import '../../../domain/media_source.dart';
import '../../playback/domain/playback_record.dart';

enum EmbyVideoSection {
  videos('全部视频'),
  watchlist('想看'),
  favorites('收藏');

  const EmbyVideoSection(this.label);
  final String label;
}

enum LibraryWatchFilter {
  all('全部'),
  watching('正在观看'),
  unwatched('未观看'),
  watched('已观看'),
  watchlist('想看'),
  favorites('喜欢');

  const LibraryWatchFilter(this.label);
  final String label;
}

enum VideoLibrarySort {
  recentlyUpdated('最近更新'),
  dateAdded('最近添加'),
  title('标题'),
  year('年份'),
  runtime('时长'),
  progress('观看进度'),
  score('评分'),
  rating('评级');

  const VideoLibrarySort(this.label);
  final String label;
}

typedef EmbyVideoDestination = ({
  String sourceId,
  EmbyVideoSection section,
  String? libraryId,
});
String embyVideoLocation(EmbyVideoDestination value) => Uri(
  pathSegments: ['', 'sources', value.sourceId],
  queryParameters: {
    if (value.libraryId != null) 'library': value.libraryId!,
    if (value.libraryId == null && value.section != EmbyVideoSection.videos)
      'section': value.section.name,
  },
).toString();

class VideoLibrarySettings {
  const VideoLibrarySettings({
    this.sort = VideoLibrarySort.recentlyUpdated,
    this.reverse = false,
    this.filter = LibraryWatchFilter.all,
    this.search = '',
    this.genre = '',
    this.cachedOnly = false,
    this.collectionOrder,
  });
  final VideoLibrarySort sort;
  final LibraryWatchFilter filter;
  final bool reverse;
  final bool cachedOnly;
  final bool? collectionOrder;
  final String search, genre;
  VideoLibrarySettings copyWith({
    VideoLibrarySort? sort,
    bool? reverse,
    LibraryWatchFilter? filter,
    String? search,
    String? genre,
    bool? cachedOnly,
    bool? collectionOrder,
  }) => VideoLibrarySettings(
    sort: sort ?? this.sort,
    reverse: reverse ?? this.reverse,
    filter: filter ?? this.filter,
    search: search ?? this.search,
    genre: genre ?? this.genre,
    cachedOnly: cachedOnly ?? this.cachedOnly,
    collectionOrder: collectionOrder ?? this.collectionOrder,
  );
  Map<String, dynamic> toJson() => {
    'sort': sort.name,
    'reverse': reverse,
    'filter': filter.name,
    if (collectionOrder != null) 'collectionOrder': collectionOrder,
  };
  factory VideoLibrarySettings.fromJson(Map<String, dynamic> value) =>
      VideoLibrarySettings(
        sort:
            VideoLibrarySort.values
                .where((s) => s.name == value['sort'])
                .firstOrNull ??
            VideoLibrarySort.recentlyUpdated,
        filter:
            LibraryWatchFilter.values
                .where((s) => s.name == value['filter'])
                .firstOrNull ??
            LibraryWatchFilter.all,
        reverse: value['reverse'] == true,
        collectionOrder: switch (value['collectionOrder']) {
          final bool order => order,
          _ => null,
        },
      );
}

class VideoLibraryEntry {
  const VideoLibraryEntry({
    required this.item,
    required this.record,
    required this.createdAt,
    this.watchlist = false,
    this.userRating,
    this.searchTerms = const [],
    this.reportedProgress,
    this.episodePlayback = const [],
    this.localFavorite = false,
    this.providerRating,
    this.metadataGenres = const [],
  });
  final IndexedMedia item;
  final PlaybackRecord record;
  final DateTime createdAt;
  final bool watchlist;
  final double? userRating;
  final List<String?> searchTerms;
  final double? reportedProgress;
  final bool localFavorite;
  final double? providerRating;
  final List<String> metadataGenres;
  List<String> get genres => item.remote?.genres ?? metadataGenres;

  bool get favorite => item.remote?.favorite ?? localFavorite;
  double? get score => item.remote?.rating ?? providerRating;

  /// Read-only projection; never write an episode position into its parent.
  final List<PlaybackRecord> episodePlayback;
  double get progress {
    final duration = record.duration.inMilliseconds;
    if (duration <= 0) return (reportedProgress ?? 0).clamp(0, 1);
    return (record.position.inMilliseconds / duration).clamp(0, 1);
  }

  bool watched(double threshold) => record.watched || progress >= threshold;
  bool get hasTrace =>
      record.position > Duration.zero ||
      record.lastPlayedAt != null ||
      progress > 0 ||
      record.watched;

  bool isWatching(double threshold) {
    if (record.watched) return false;
    if (item.isSeries && episodePlayback.isNotEmpty) {
      var trace = false, remaining = false;
      for (final episode in episodePlayback) {
        final duration = episode.duration.inMilliseconds;
        final progress = duration > 0
            ? episode.position.inMilliseconds / duration
            : 0.0;
        trace |=
            episode.watched ||
            episode.position > Duration.zero ||
            episode.lastPlayedAt != null;
        remaining |= !episode.watched && progress < threshold;
      }
      if (!remaining) return false;
      if (trace) return true;
    }
    return hasTrace && !watched(threshold);
  }

  VideoLibraryEntry withEpisodePlayback(List<PlaybackRecord> records) =>
      VideoLibraryEntry(
        item: item,
        record: record,
        createdAt: createdAt,
        watchlist: watchlist,
        userRating: userRating,
        searchTerms: searchTerms,
        reportedProgress: reportedProgress,
        episodePlayback: List.unmodifiable(records),
        localFavorite: localFavorite,
        providerRating: providerRating,
        metadataGenres: metadataGenres,
      );
}

/// PinyinSearchMatcher's substring/full-pinyin/initial matching. No network or
/// per-keystroke library enumeration. Keep the same bounded source-form cache.
class LibrarySearchMatcher {
  static final _cache = <String, ({String joined, String initials})>{};
  static final _latin = RegExp(r'^[a-z0-9 ]+$');
  static final _words = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static bool matches(String raw, Iterable<String?> fields) {
    final query = raw.trim().toLowerCase();
    if (query.isEmpty) return true;
    for (final field in fields) {
      if (field == null || field.isEmpty) continue;
      final lower = field.toLowerCase();
      if (lower.contains(query)) return true;
      if (!_latin.hasMatch(query)) continue;
      if (_cache.length >= 40000) _cache.clear();
      final forms = _cache.putIfAbsent(lower, () {
        final converted = lower.replaceAllMapped(
          RegExp(r'[\u3400-\u9fff]+'),
          (m) =>
              ' ${PinyinHelper.getPinyinE(m[0]!, separator: ' ', format: PinyinFormat.WITHOUT_TONE, defPinyin: ' ')} ',
        );
        final words = _words.allMatches(converted).map((m) => m[0]!).toList();
        return (joined: words.join(), initials: words.map((w) => w[0]).join());
      });
      if (forms.joined.contains(query) || forms.initials.contains(query)) {
        return true;
      }
    }
    return false;
  }
}

/// Numeric title segments follow localizedStandardCompare. Locale-specific
/// collation is a platform parity check, not a server sort request.
int libraryTitleCompare(String a, String b) {
  if (a == b) return 0;
  return _compareTitleParts(_titleParts(a), _titleParts(b));
}

typedef _TitlePart = ({String text, BigInt? number});
final _titleSegments = RegExp(r'(\d+)|\D+');

List<_TitlePart> _titleParts(String title) => [
  for (final match in _titleSegments.allMatches(title.toLowerCase()))
    (
      text: match[0]!,
      number: match[1] == null ? null : BigInt.parse(match[1]!),
    ),
];

int _compareTitleParts(List<_TitlePart> left, List<_TitlePart> right) {
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i].number, y = right[i].number;
    final result = x != null && y != null
        ? x.compareTo(y)
        : left[i].text.compareTo(right[i].text);
    if (result != 0) return result;
  }
  return left.length.compareTo(right.length);
}

List<VideoLibraryEntry> filterVideoLibrary(
  List<VideoLibraryEntry> scoped,
  VideoLibrarySettings settings,
  double threshold, {
  bool preserveOrder = false,
}) {
  final result = scoped.where((e) {
    final matched = switch (settings.filter) {
      LibraryWatchFilter.all => true,
      LibraryWatchFilter.watching => e.isWatching(threshold),
      LibraryWatchFilter.unwatched => !e.watched(threshold),
      LibraryWatchFilter.watched => e.watched(threshold),
      LibraryWatchFilter.watchlist => e.watchlist,
      LibraryWatchFilter.favorites => e.favorite,
    };
    return matched &&
        (settings.genre.isEmpty || e.genres.contains(settings.genre)) &&
        LibrarySearchMatcher.matches(settings.search, e.searchTerms);
  }).toList();
  if (preserveOrder) {
    return settings.reverse ? result.reversed.toList() : result;
  }
  // Parse each participating title at most once per sort, including primary
  // numeric ties. This cache dies with the query: no persistent library copy
  // or cross-isolate cache whose size grows as users browse different sources.
  final titleParts = <String, List<_TitlePart>>{};
  int compareTitles(String a, String b) {
    if (a == b) return 0;
    return _compareTitleParts(
      titleParts.putIfAbsent(a, () => _titleParts(a)),
      titleParts.putIfAbsent(b, () => _titleParts(b)),
    );
  }

  result.sort((a, b) {
    final primary = switch (settings.sort) {
      VideoLibrarySort.title => compareTitles(a.item.title, b.item.title),
      VideoLibrarySort.recentlyUpdated =>
        (b.item.updatedAt ?? b.item.modified).compareTo(
          a.item.updatedAt ?? a.item.modified,
        ),
      VideoLibrarySort.dateAdded => b.createdAt.compareTo(a.createdAt),
      VideoLibrarySort.year => (b.item.year ?? 0).compareTo(a.item.year ?? 0),
      VideoLibrarySort.runtime => (b.item.remote?.durationMs ?? 0).compareTo(
        a.item.remote?.durationMs ?? 0,
      ),
      VideoLibrarySort.progress => b.progress.compareTo(a.progress),
      VideoLibrarySort.score => (b.score ?? 0).compareTo(a.score ?? 0),
      VideoLibrarySort.rating => (b.userRating ?? 0).compareTo(
        a.userRating ?? 0,
      ),
    };
    if (primary != 0) return settings.reverse ? -primary : primary;
    final title = settings.sort == VideoLibrarySort.title
        ? 0
        : compareTitles(a.item.title, b.item.title);
    if (title != 0) return title;
    final id = a.item.identity.localId.compareTo(b.item.identity.localId);
    return id != 0
        ? id
        : a.item.identity.sourceId.compareTo(b.item.identity.sourceId);
  });
  return result;
}
