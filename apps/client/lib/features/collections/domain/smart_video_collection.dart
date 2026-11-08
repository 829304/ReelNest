import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../home/domain/home_snapshot.dart';

enum SmartVideoCollectionMediaScope {
  all('全部', null),
  movies('电影', 'movie'),
  tvShows('电视剧', 'tvShow'),
  anime('动漫', 'anime'),
  documentaries('纪录片', 'documentary'),
  variety('综艺', 'variety'),
  homeVideos('其他视频', 'homeVideo'),
  other('其他', 'other');

  const SmartVideoCollectionMediaScope(this.label, this.mediaType);
  final String label;
  final String? mediaType;
}

enum SmartVideoCollectionStateFilter {
  any('不限'),
  watchlist('想看'),
  favorites('喜欢'),
  watching('正在观看'),
  unwatched('未观看'),
  watched('已观看');

  const SmartVideoCollectionStateFilter(this.label);
  final String label;
}

enum SmartVideoCollectionRecency {
  anytime('不限', 0),
  sevenDays('最近 7 天', 7),
  thirtyDays('最近 30 天', 30),
  ninetyDays('最近 90 天', 90);

  const SmartVideoCollectionRecency(this.label, this.days);
  final String label;
  final int days;
}

enum SmartVideoCollectionRuleMatchMode {
  all('满足全部'),
  any('满足任一');

  const SmartVideoCollectionRuleMatchMode(this.label);
  final String label;
}

enum SmartVideoCollectionYearRule {
  any('不限'),
  since2020('2020 年以后'),
  since2010('2010 年以后'),
  since2000('2000 年以后'),
  before2000('2000 年以前'),
  before1990('1990 年以前');

  const SmartVideoCollectionYearRule(this.label);
  final String label;
  bool matches(int? year) =>
      year != null &&
      switch (this) {
        any => true,
        since2020 => year >= 2020,
        since2010 => year >= 2010,
        since2000 => year >= 2000,
        before2000 => year < 2000,
        before1990 => year < 1990,
      };
}

enum SmartVideoCollectionProviderRatingRule {
  any('不限'),
  atLeastNine('9 分以上'),
  atLeastEight('8 分以上'),
  atLeastSeven('7 分以上'),
  belowSix('低于 6 分'),
  unrated('暂无评分');

  const SmartVideoCollectionProviderRatingRule(this.label);
  final String label;
  bool matches(double? raw) {
    final rating = _finite(raw);
    return switch (this) {
      any => true,
      atLeastNine => rating != null && rating >= 9,
      atLeastEight => rating != null && rating >= 8,
      atLeastSeven => rating != null && rating >= 7,
      belowSix => rating != null && rating < 6,
      unrated => rating == null,
    };
  }
}

enum SmartVideoCollectionUserRatingRule {
  any('不限'),
  fiveStars('5 星'),
  atLeastFour('4 星以上'),
  atLeastThree('3 星以上'),
  rated('已评级'),
  unrated('未评级');

  const SmartVideoCollectionUserRatingRule(this.label);
  final String label;
  bool matches(double? raw) {
    final rating = _finite(raw);
    return switch (this) {
      any => true,
      fiveStars => rating != null && rating >= 5,
      atLeastFour => rating != null && rating >= 4,
      atLeastThree => rating != null && rating >= 3,
      rated => rating != null,
      unrated => rating == null,
    };
  }
}

enum SmartVideoCollectionSourceRule {
  any('不限'),
  local('本地与挂载源'),
  emby('远程媒体库');

  const SmartVideoCollectionSourceRule(this.label);
  final String label;
}

class SmartVideoCollectionRules {
  const SmartVideoCollectionRules({
    this.matchMode = SmartVideoCollectionRuleMatchMode.all,
    this.year = SmartVideoCollectionYearRule.any,
    this.providerRating = SmartVideoCollectionProviderRatingRule.any,
    this.userRating = SmartVideoCollectionUserRatingRule.any,
    this.genreKeyword = '',
    this.source = SmartVideoCollectionSourceRule.any,
  });
  final SmartVideoCollectionRuleMatchMode matchMode;
  final SmartVideoCollectionYearRule year;
  final SmartVideoCollectionProviderRatingRule providerRating;
  final SmartVideoCollectionUserRatingRule userRating;
  final String genreKeyword;
  final SmartVideoCollectionSourceRule source;

  SmartVideoCollectionRules copyWith({
    SmartVideoCollectionRuleMatchMode? matchMode,
    SmartVideoCollectionYearRule? year,
    SmartVideoCollectionProviderRatingRule? providerRating,
    SmartVideoCollectionUserRatingRule? userRating,
    String? genreKeyword,
    SmartVideoCollectionSourceRule? source,
  }) => SmartVideoCollectionRules(
    matchMode: matchMode ?? this.matchMode,
    year: year ?? this.year,
    providerRating: providerRating ?? this.providerRating,
    userRating: userRating ?? this.userRating,
    genreKeyword: (genreKeyword ?? this.genreKeyword).trim(),
    source: source ?? this.source,
  );

  Map<String, Object?> toJson() => {
    'matchMode': matchMode.name,
    'year': year.name,
    'providerRating': providerRating.name,
    'userRating': userRating.name,
    'genreKeyword': genreKeyword.trim(),
    'source': source.name,
  };
  factory SmartVideoCollectionRules.fromJson(Map<String, dynamic> value) =>
      SmartVideoCollectionRules(
        matchMode: _enum(
          value['matchMode'],
          SmartVideoCollectionRuleMatchMode.values,
          SmartVideoCollectionRuleMatchMode.all,
        ),
        year: _enum(
          value['year'],
          SmartVideoCollectionYearRule.values,
          SmartVideoCollectionYearRule.any,
        ),
        providerRating: _enum(
          value['providerRating'],
          SmartVideoCollectionProviderRatingRule.values,
          SmartVideoCollectionProviderRatingRule.any,
        ),
        userRating: _enum(
          value['userRating'],
          SmartVideoCollectionUserRatingRule.values,
          SmartVideoCollectionUserRatingRule.any,
        ),
        genreKeyword:
            (value['genreKeyword'] is String
                    ? value['genreKeyword'] as String
                    : '')
                .trim(),
        source: _enum(
          value['source'],
          SmartVideoCollectionSourceRule.values,
          SmartVideoCollectionSourceRule.any,
        ),
      );
}

class SmartVideoCollection {
  SmartVideoCollection({
    this.id = '',
    this.name = '新建智能集合',
    this.mediaScope = SmartVideoCollectionMediaScope.all,
    this.stateFilter = SmartVideoCollectionStateFilter.any,
    this.recency = SmartVideoCollectionRecency.anytime,
    this.rules = const SmartVideoCollectionRules(),
    this.showOnHome = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  final String id, name;
  final SmartVideoCollectionMediaScope mediaScope;
  final SmartVideoCollectionStateFilter stateFilter;
  final SmartVideoCollectionRecency recency;
  final SmartVideoCollectionRules rules;
  final bool showOnHome;
  final DateTime createdAt, updatedAt;

  SmartVideoCollection copyWith({
    String? id,
    String? name,
    SmartVideoCollectionMediaScope? mediaScope,
    SmartVideoCollectionStateFilter? stateFilter,
    SmartVideoCollectionRecency? recency,
    SmartVideoCollectionRules? rules,
    bool? showOnHome,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => SmartVideoCollection(
    id: id ?? this.id,
    name: name ?? this.name,
    mediaScope: mediaScope ?? this.mediaScope,
    stateFilter: stateFilter ?? this.stateFilter,
    recency: recency ?? this.recency,
    rules: rules ?? this.rules,
    showOnHome: showOnHome ?? this.showOnHome,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  bool matches(
    HomeVideo video, {
    required double watchedThreshold,
    required DateTime now,
  }) {
    final item = video.item;
    final type = item.displayType;
    if (item.parentId != null ||
        !const {
          'movie',
          'tvShow',
          'anime',
          'documentary',
          'variety',
          'homeVideo',
          'other',
        }.contains(type)) {
      return false;
    }
    if (mediaScope.mediaType != null && type != mediaScope.mediaType) {
      return false;
    }
    final entry = video.entry;
    final threshold =
        watchedThreshold.isFinite &&
            watchedThreshold > 0 &&
            watchedThreshold <= 1
        ? watchedThreshold
        : .9;
    final rawProgress = entry.record.duration.inMicroseconds > 0
        ? entry.record.position.inMicroseconds /
              entry.record.duration.inMicroseconds
        : entry.reportedProgress ?? 0;
    final progress = rawProgress.isFinite ? rawProgress.clamp(0.0, 1.0) : 0.0;
    final watched = entry.record.watched || progress >= threshold;
    final trace =
        entry.record.lastPlayedAt != null ||
        entry.record.position.inMicroseconds > 0 ||
        progress > 0 ||
        entry.record.watched;
    final checks = <bool>[
      if (stateFilter != SmartVideoCollectionStateFilter.any)
        switch (stateFilter) {
          SmartVideoCollectionStateFilter.any => true,
          SmartVideoCollectionStateFilter.watchlist => entry.watchlist,
          SmartVideoCollectionStateFilter.favorites => entry.favorite,
          SmartVideoCollectionStateFilter.watching => trace && !watched,
          SmartVideoCollectionStateFilter.unwatched => !watched,
          SmartVideoCollectionStateFilter.watched => watched,
        },
      if (recency != SmartVideoCollectionRecency.anytime)
        !entry.createdAt.isBefore(_calendarDays(now, -recency.days)),
      if (rules.year != SmartVideoCollectionYearRule.any)
        rules.year.matches(item.year),
      if (rules.providerRating != SmartVideoCollectionProviderRatingRule.any)
        rules.providerRating.matches(video.metadataRating ?? entry.score),
      if (rules.userRating != SmartVideoCollectionUserRatingRule.any)
        rules.userRating.matches(entry.userRating),
      if (rules.genreKeyword.trim().isNotEmpty)
        _genreMatches(
          video.genres.isNotEmpty
              ? video.genres
              : item.remote?.genres ?? const [],
          rules.genreKeyword,
        ),
      if (rules.source != SmartVideoCollectionSourceRule.any)
        rules.source == SmartVideoCollectionSourceRule.emby
            ? video.source.kind.isRemoteVideoSource
            : !video.source.kind.isRemoteVideoSource,
    ];
    return checks.isEmpty ||
        (rules.matchMode == SmartVideoCollectionRuleMatchMode.all
            ? checks.every((value) => value)
            : checks.any((value) => value));
  }

  DateTime? nextExpiry(Iterable<HomeVideo> matching, DateTime now) {
    if (recency.days == 0) return null;
    DateTime? next;
    for (final video in matching) {
      final expiry = _calendarDays(
        video.entry.createdAt,
        recency.days,
      ).add(const Duration(milliseconds: 1));
      if (expiry.isAfter(now) && (next == null || expiry.isBefore(next))) {
        next = expiry;
      }
    }
    return next;
  }
}

DateTime _calendarDays(DateTime value, int days) {
  final date = value.toLocal();
  return DateTime(
    date.year,
    date.month,
    date.day + days,
    date.hour,
    date.minute,
    date.second,
    date.millisecond,
    date.microsecond,
  );
}

double? _finite(double? value) =>
    value != null && value.isFinite ? value : null;
T _enum<T extends Enum>(Object? raw, List<T> values, T fallback) =>
    values.where((value) => value.name == raw).firstOrNull ?? fallback;

String _fold(String text) {
  final width = text.replaceAllMapped(
    RegExp(r'[\u3000\uff01-\uffef]+'),
    (match) => unorm.nfkc(match[0]!),
  );
  return unorm
      .nfc(unorm.nfd(width).replaceAll(RegExp(r'[\u0300-\u036f]'), ''))
      .toLowerCase()
      .replaceAll('ß', 'ss')
      .replaceAll('ς', 'σ');
}

bool _genreMatches(Iterable<String> genres, String keyword) {
  final text = _fold(genres.join(' '));
  final tokens = _fold(keyword)
      .split(RegExp(r'[,，\s]+'))
      .where((token) => token.isNotEmpty);
  return text.isNotEmpty && tokens.any(text.contains);
}
