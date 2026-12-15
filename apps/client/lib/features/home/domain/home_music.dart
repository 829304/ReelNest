import 'dart:math' as math;

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../music/domain/music_library.dart';
import '../../music/domain/music_playlist.dart';
import '../../../domain/video_library.dart';
import '../../../domain/media_order.dart';
import 'home_recommendation.dart';
import 'home_search.dart';

bool homeAcceptsMusic(MediaSource source) => switch (source.mediaType) {
  SourceMediaType.privateCollection || SourceMediaType.photo => false,
  _ =>
    source.kind.isRemoteVideoSource ||
        (source.kind.isDirectorySource &&
            (source.mediaType == SourceMediaType.music ||
                source.mediaType == SourceMediaType.auto)),
};

String homeMusicScope(Iterable<MediaSource> sources) =>
    sources.where(homeAcceptsMusic).map(homeSearchScope).join('\n');

class HomeMusicIndex {
  const HomeMusicIndex({
    this.tracks = const [],
    this.loading = false,
    this.errors = const {},
  });

  final List<MusicTrack> tracks;
  final bool loading;
  final Map<String, String> errors;
}

typedef HomeMusicMix = ({String name, List<MusicTrack> tracks});

class HomeMusicBoard {
  const HomeMusicBoard({
    this.recommended = const [],
    this.recent = const [],
    this.mixes = const [],
  });
  final List<MusicTrack> recommended, recent;
  final List<HomeMusicMix> mixes;
}

List<MusicTrack> searchHomeMusic(List<MusicTrack> tracks, String query) {
  final result = tracks
      .where(
        (track) => LibrarySearchMatcher.matches(query, [
          track.title,
          track.artist,
          track.album,
          track.genre,
        ]),
      )
      .toList();
  return result..sort(_compare);
}

int _compare(MusicTrack a, MusicTrack b) {
  final title = libraryTitleCompare(a.title, b.title);
  if (title != 0) return title;
  final source = a.identity.sourceId.compareTo(b.identity.sourceId);
  return source == 0
      ? a.identity.localId.compareTo(b.identity.localId)
      : source;
}

String _id(MusicTrack track) =>
    '${track.identity.sourceId}|${track.identity.localId}';

/// MediaLib HomeView music profile, daily variation and diversity penalties.
HomeMusicBoard buildHomeMusic(
  List<MusicTrack> tracks,
  List<MusicPlaylist> playlists,
  DateTime now,
) {
  if (tracks.isEmpty) return const HomeMusicBoard();
  final seed = HomeRecommendationPolicy.daySeed(now);
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  final recent =
      tracks
          .where(
            (track) =>
                track.lastPlayedAt != null ||
                (track.listeningProgress > 0 && track.listeningProgress < .98),
          )
          .toList()
        ..sort((a, b) {
          final date = (b.lastPlayedAt ?? b.addedAt ?? epoch).compareTo(
            a.lastPlayedAt ?? a.addedAt ?? epoch,
          );
          return date != 0 ? date : _compare(a, b);
        });
  final styles = <MusicTrack, Map<String, String>>{};
  final taste = <MusicTrack, Set<String>>{};
  final signal = <MusicTrack>{};
  final weights = <String, double>{};
  final buckets = <String, List<MusicTrack>>{};
  double elapsed(DateTime? date) => date == null
      ? double.infinity
      : math.max(0, now.difference(date).inSeconds / 86400);
  double recency(DateTime? date, double days) =>
      math.max(0, 1 - elapsed(date) / days);
  for (final track in tracks) {
    final genres = HomeRecommendationPolicy.genres([?track.genre]);
    styles[track] = genres;
    if (!track.remote || track.remoteArtworkId != null) {
      for (final key in genres.keys) {
        (buckets[key] ??= []).add(track);
      }
    }
    final tokens =
        (genres.isNotEmpty
                ? genres
                : HomeRecommendationPolicy.genres([
                    ?track.artist,
                    ?track.album,
                  ]))
            .keys
            .where((key) => key.length >= 2)
            .toSet();
    taste[track] = tokens;
    final weight =
        track.playCount * .35 +
        (track.favorite ? 3 : 0) +
        math.max(0, 2.2 - elapsed(track.lastPlayedAt) / 28);
    if (weight <= 0 || tokens.isEmpty) continue;
    signal.add(track);
    for (final token in tokens) {
      weights.update(
        token,
        (value) => value + weight / tokens.length,
        ifAbsent: () => weight / tokens.length,
      );
    }
  }
  final maxWeight = weights.values.fold(0.0, math.max);
  final scores = <MusicTrack, double>{};
  for (final track in tracks) {
    final duration = track.duration?.inSeconds ?? 0;
    final affinity = taste[track]!.fold(
      0.0,
      (sum, token) => sum + (weights[token] ?? 0),
    );
    scores[track] =
        math.min(track.playCount, 40) * .08 +
        (track.playCount <= 2 ? .48 : 0) +
        (track.favorite ? 1.6 : 0) +
        recency(track.lastPlayedAt, 45) * 1.1 +
        recency(track.addedAt, 180) * .35 +
        (maxWeight == 0 ? 0 : math.min(affinity / maxWeight, 2.4) * 1.45) +
        HomeRecommendationPolicy.dailyValue(_id(track), seed, 'item') * 2.2 +
        (duration >= 60 && duration <= 900 ? .18 : 0) -
        (elapsed(track.lastPlayedAt) < 20 / 24 ? .82 : 0) -
        (signal.contains(track) && track.playCount > 8 ? .55 : 0);
  }

  List<MusicTrack> rank(Iterable<MusicTrack> candidates, [String? style]) {
    final pool = candidates.toList();
    final result = <MusicTrack>[];
    final genres = <String, int>{}, sources = <String, int>{};
    final styleVariation = <MusicTrack, double>{
      if (style != null)
        for (final track in pool)
          track:
              HomeRecommendationPolicy.dailyValue(
                _id(track),
                seed,
                'music-style-$style',
              ) *
              1.2,
    };
    while (pool.isNotEmpty && result.length < 30) {
      var best = 0;
      var bestScore = -double.infinity;
      for (var i = 0; i < pool.length; i++) {
        final track = pool[i];
        final repeated = styles[track]!.keys.fold(
          0.0,
          (sum, key) => sum + (genres[key] ?? 0) * .28,
        );
        final score =
            scores[track]! +
            (styleVariation[track] ?? 0) -
            math.min(repeated, 1.4) -
            (sources[track.identity.sourceId] ?? 0) * .16;
        if (score > bestScore ||
            (score == bestScore && _compare(track, pool[best]) < 0)) {
          best = i;
          bestScore = score;
        }
      }
      final pick = pool.removeAt(best);
      result.add(pick);
      sources.update(pick.identity.sourceId, (n) => n + 1, ifAbsent: () => 1);
      for (final key in styles[pick]!.keys) {
        genres.update(key, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return result;
  }

  final recommended = rank(
    tracks.where((track) => !track.remote || track.remoteArtworkId != null),
  );
  if (recommended.isEmpty) {
    return HomeMusicBoard(recent: recent.take(6).toList());
  }
  final genreKeys = buckets.keys
      .where((key) => buckets[key]!.length >= 3)
      .toList();
  double genreScore(String key) =>
      math.min(buckets[key]!.length, 36) * .10 +
      math.min((weights[key] ?? 0) / math.max(maxWeight, 1), 1.8) * 1.35 +
      HomeRecommendationPolicy.dailyValue(key, seed, 'style-playlist') * 2.4;
  genreKeys.sort((a, b) => genreScore(b).compareTo(genreScore(a)));
  HomeMusicMix mix = (name: '今日推荐', tracks: recommended);
  if (genreKeys.firstOrNull case final genre?) {
    final pool = buckets[genre]!;
    mix = (name: '${styles[pool.first]![genre]}精选', tracks: rank(pool, genre));
  } else {
    final manual =
        playlists
            .where((item) => item.rule == null && item.items.isNotEmpty)
            .toList()
          ..sort(
            (a, b) =>
                HomeRecommendationPolicy.dailyValue(
                  b.id,
                  seed,
                  'playlist',
                ).compareTo(
                  HomeRecommendationPolicy.dailyValue(a.id, seed, 'playlist'),
                ),
          );
    for (final playlist in manual) {
      final entries = playlist.resolve(tracks);
      if (entries.isNotEmpty) {
        mix = (name: playlist.name, tracks: entries);
        break;
      }
    }
  }
  final used = mix.tracks.map((track) => track.identity).toSet();
  final reversed = recommended.toList()
    ..sort((a, b) => _id(b).compareTo(_id(a)));
  return HomeMusicBoard(
    recommended: recommended,
    recent: recent.take(6).toList(),
    mixes: [
      mix,
      (
        name: mix.name.contains('推荐') ? '标签电台' : '每日歌单',
        tracks: [
          ...reversed.where((track) => !used.contains(track.identity)),
          ...reversed.where((track) => used.contains(track.identity)),
        ],
      ),
    ],
  );
}
