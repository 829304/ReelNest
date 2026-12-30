import 'dart:typed_data';

import 'package:lpinyin/lpinyin.dart';

import 'media_order.dart';
import 'media_source.dart';
import 'playback_record.dart';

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

class VideoLibrarySettings {
  const VideoLibrarySettings({
    this.sort = VideoLibrarySort.recentlyUpdated,
    this.reverse = false,
    this.filter = LibraryWatchFilter.all,
    this.search = '',
    this.genre = '',
    this.year = 0,
    this.minimumScore = 0,
    this.sourceId = '',
    this.cachedOnly = false,
    this.collectionOrder,
  });
  final VideoLibrarySort sort;
  final LibraryWatchFilter filter;
  final bool reverse;
  final bool cachedOnly;
  final bool? collectionOrder;
  // Session-only refinements, like search and genre.
  final String search, genre, sourceId;
  final int year, minimumScore;
  VideoLibrarySettings copyWith({
    VideoLibrarySort? sort,
    bool? reverse,
    LibraryWatchFilter? filter,
    String? search,
    String? genre,
    int? year,
    int? minimumScore,
    String? sourceId,
    bool? cachedOnly,
    bool? collectionOrder,
  }) => VideoLibrarySettings(
    sort: sort ?? this.sort,
    reverse: reverse ?? this.reverse,
    filter: filter ?? this.filter,
    search: search ?? this.search,
    genre: genre ?? this.genre,
    year: year ?? this.year,
    minimumScore: minimumScore ?? this.minimumScore,
    sourceId: sourceId ?? this.sourceId,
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

typedef _SearchForms = ({String joined, String initials});

/// PinyinSearchMatcher's substring, full-pinyin and initials matching.
class LibrarySearchMatcher {
  static final _cache = <String, _SearchForms>{};
  static void clearCachedForms() => _cache.clear();
  static final _han = RegExp(r'[\u3400-\u9fff]+');
  static final _latin = RegExp(r'^[a-z0-9 ]+$');
  static final _words = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static final _characters = List<_SearchForms?>.filled(65536, null);
  static final _simplified = _simplifiedCodes();
  static final _phraseLengths = _phrasePrefixLengths();

  static Uint16List _simplifiedCodes() {
    final codes = Uint16List(65536);
    for (var i = 0; i < codes.length; i++) {
      codes[i] = i;
    }
    for (final entry in ChineseHelper.chineseMap.entries) {
      if (entry.key.length == 1 && entry.value.length == 1) {
        codes[entry.key.codeUnitAt(0)] = entry.value.codeUnitAt(0);
      }
    }
    return codes;
  }

  static Map<int, int> _phrasePrefixLengths() {
    final lengths = <int, int>{};
    for (final word in PinyinHelper.multiPinyinMap.keys) {
      if (word.length < 2) continue;
      final key = word.codeUnitAt(0) << 16 | word.codeUnitAt(1);
      if (word.length > (lengths[key] ?? 0)) lengths[key] = word.length;
    }
    return lengths;
  }

  static _SearchForms _characterForms(int code) {
    final character = String.fromCharCode(code);
    if (!ChineseHelper.isChinese(character)) return _wordForms(character);
    final readings = PinyinHelper.convertToPinyinArray(
      character,
      PinyinFormat.WITHOUT_TONE,
    );
    return _wordForms(readings.firstOrNull ?? '');
  }

  static _SearchForms _wordForms(String text) {
    final words = _words.allMatches(text).map((m) => m[0]!).toList();
    return (joined: words.join(), initials: words.map((w) => w[0]).join());
  }

  // Tokenize each syllable once per isolate. Dictionary phrases still take
  // priority over single characters, including in long episode descriptions.
  static _SearchForms _forms(String text) {
    final joined = StringBuffer(), initials = StringBuffer();
    void append(_SearchForms forms) {
      joined.write(forms.joined);
      initials.write(forms.initials);
    }

    final lengths = _phraseLengths;
    var start = 0;
    for (final match in _han.allMatches(text)) {
      if (match.start > start) {
        append(_wordForms(text.substring(start, match.start)));
      }
      start = match.end;
      var i = match.start;
      while (i < match.end) {
        final code = _simplified[text.codeUnitAt(i)];
        final length = i + 1 < match.end
            ? lengths[code << 16 | _simplified[text.codeUnitAt(i + 1)]]
            : null;
        if (length != null) {
          final phrase = PinyinHelper.convertToMultiPinyin(
            ChineseHelper.convertToSimplifiedChinese(
              text.substring(i, (i + length).clamp(i, match.end)),
            ),
            ' ',
            PinyinFormat.WITHOUT_TONE,
          );
          if (phrase != null) {
            append(_wordForms(phrase.pinyin!));
            i += phrase.word!.length;
            continue;
          }
        }
        i++;
        append(_characters[code] ??= _characterForms(code));
      }
    }
    if (start < text.length) append(_wordForms(text.substring(start)));
    return (joined: joined.toString(), initials: initials.toString());
  }

  static _SearchForms _cachedForms(String lower) {
    if (_cache.length >= 40000) _cache.clear();
    return _cache.putIfAbsent(lower, () => _forms(lower));
  }

  static bool usesSearchForms(String query) =>
      _latin.hasMatch(query) && !query.contains(' ');

  // Every contiguous ASCII word survives tokenization. NUL keeps matches
  // inside a single field and separates initials from full spellings.
  static String searchForms(Iterable<String?> fields) {
    final buffer = StringBuffer();
    for (final field in fields) {
      if (field == null || field.isEmpty) continue;
      final forms = _cachedForms(field.toLowerCase());
      buffer
        ..write(forms.joined)
        ..writeCharCode(0)
        ..write(forms.initials)
        ..writeCharCode(0);
    }
    return buffer.toString();
  }

  static bool matches(String raw, Iterable<String?> fields) {
    final query = raw.trim().toLowerCase();
    if (query.isEmpty) return true;
    final latin = usesSearchForms(query);
    for (final field in fields) {
      if (field == null || field.isEmpty) continue;
      final lower = field.toLowerCase();
      if (lower.contains(query)) return true;
      if (!latin) continue;
      final forms = _cachedForms(lower);
      if (forms.joined.contains(query) || forms.initials.contains(query)) {
        return true;
      }
    }
    return false;
  }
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
        (settings.year == 0 || e.item.year == settings.year) &&
        (settings.minimumScore == 0 ||
            (e.score ?? 0) >= settings.minimumScore) &&
        (settings.sourceId.isEmpty ||
            e.item.identity.sourceId == settings.sourceId) &&
        (settings.genre.isEmpty || e.genres.contains(settings.genre)) &&
        LibrarySearchMatcher.matches(settings.search, e.searchTerms);
  }).toList();
  if (preserveOrder) {
    return settings.reverse ? result.reversed.toList() : result;
  }
  final compareTitles = libraryTitleSorter();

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
