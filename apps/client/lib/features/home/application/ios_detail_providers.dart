import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/emby/emby_season.dart';
import '../../../domain/media_source.dart';
import '../../playback/data/playback_repository.dart';
import '../../../platform/share_text.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../playback/application/playback_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../domain/home_snapshot.dart';

/// Root item for the one iOS work detail page.
///
/// Episodes never get a standalone detail page: opening one resolves its
/// parent work and otherwise shows an explicit unavailable state.
class IosDetailResolution {
  const IosDetailResolution({this.root, this.error});

  final IndexedMedia? root;
  final Object? error;
}

final iosDetailRootProvider = FutureProvider.autoDispose
    .family<IosDetailResolution, HomeVideo>((ref, video) async {
      ref.watch(sourceChangesProvider);
      final item = video.item;
      if (item.type != 'episode') return IosDetailResolution(root: item);
      final parentId = item.parentId;
      if (parentId == null) {
        return const IosDetailResolution(error: SourceFailure('无法确定该剧集所属的作品。'));
      }
      try {
        final root = await ref.watch(sourceRepositoryProvider).media((
          sourceId: item.identity.sourceId,
          localId: parentId,
        ));
        if (root.type == 'episode') {
          return const IosDetailResolution(
            error: SourceFailure('该剧集所属的作品不可用。'),
          );
        }
        return IosDetailResolution(root: root);
      } catch (error) {
        return IosDetailResolution(error: error);
      }
    });

/// One season combines local episode counts with optional server metadata
/// (artwork, overview and dates). Missing server metadata keeps the index.
class IosSeasonEntry {
  const IosSeasonEntry({required this.indexed, this.remote});

  final IndexedSeason indexed;
  final EmbySeason? remote;

  int? get number => indexed.number;
  String get key => indexed.key;
  int get episodeCount => indexed.episodeCount;
  String get title => indexed.title;
}

typedef IosSeriesSeasonsKey = ({MediaIdentity series, int revision});

final iosSeriesSeasonsProvider = FutureProvider.autoDispose
    .family<List<IosSeasonEntry>, IosSeriesSeasonsKey>((ref, key) async {
      final indexed = await ref.watch(sourceSeasonsProvider(key.series).future);
      if (indexed.isEmpty) return const <IosSeasonEntry>[];
      try {
        final item = await ref
            .watch(sourceRepositoryProvider)
            .media(key.series);
        final remote = await ref.watch(embyConnectionProvider).seasons(item);
        final byNumber = <int, EmbySeason>{
          for (final season in remote)
            if (season.indexNumber != null) season.indexNumber!: season,
        };
        return [
          for (final season in indexed)
            IosSeasonEntry(indexed: season, remote: byNumber[season.number]),
        ];
      } catch (_) {
        return [for (final season in indexed) IosSeasonEntry(indexed: season)];
      }
    });

/// Best resume episode across every season of a work.
///
/// Prefers the most recently played in-progress episode (or the largest
/// progress position when the server does not provide play timestamps). Used
/// only to choose the initial season/episode of the series detail page.
final iosSeriesResumeProvider = FutureProvider.autoDispose
    .family<IndexedMedia?, MediaIdentity>((ref, series) async {
      ref.watch(sourceChangesProvider);
      final repository = ref.watch(sourceRepositoryProvider);
      try {
        final seasons = await repository.seasons(series);
        if (seasons.isEmpty) return null;
        final playback = PlaybackRepository(repository.database);
        IndexedMedia? best;
        DateTime? bestAt;
        var bestPosition = -1;
        for (final season in seasons) {
          final episodes = <IndexedMedia>[];
          var offset = 0;
          while (offset < 10000) {
            final page = await repository.episodes(
              series,
              seasonNumber: season.number,
              offset: offset,
              limit: 200,
            );
            episodes.addAll(page.items);
            if (page.items.isEmpty || episodes.length >= page.total) break;
            offset += page.items.length;
          }
          if (episodes.isEmpty) continue;
          final records = await playback.readMany(
            episodes.map((episode) => episode.identity),
          );
          for (final episode in episodes) {
            final record = records[episode.identity];
            if (record == null ||
                record.watched ||
                record.position <= Duration.zero) {
              continue;
            }
            final progress = record.duration > Duration.zero
                ? record.position.inMilliseconds /
                      record.duration.inMilliseconds
                : 0.0;
            if (progress >= .95) continue;
            final at = record.lastPlayedAt;
            var better = best == null;
            if (!better) {
              if (at != null && bestAt != null) {
                better = at.isAfter(bestAt);
              } else if (at != null && bestAt == null) {
                better = true;
              } else if (at == null && bestAt == null) {
                better = record.position.inMilliseconds > bestPosition;
              }
            }
            if (better) {
              best = episode;
              bestAt = at;
              bestPosition = record.position.inMilliseconds;
            }
          }
        }
        return best;
      } catch (_) {
        return null;
      }
    });

typedef IosRelatedKey = ({MediaIdentity identity, int revision});

final iosRelatedProvider = FutureProvider.autoDispose
    .family<List<EmbySimilarItem>, IosRelatedKey>((ref, key) async {
      try {
        final item = await ref
            .watch(sourceRepositoryProvider)
            .media(key.identity);
        return await ref.watch(embyConnectionProvider).similar(item);
      } catch (_) {
        return const <EmbySimilarItem>[];
      }
    });

typedef IosSeasonEpisodesKey = ({MediaIdentity series, int? season});

/// All episodes for one season of a series, read from the shared index so the
/// iOS detail page can present every episode instead of a single desktop page.
final iosSeasonEpisodesProvider = FutureProvider.autoDispose
    .family<List<IndexedMedia>, IosSeasonEpisodesKey>((ref, key) async {
      final repository = ref.watch(sourceRepositoryProvider);
      ref.watch(sourceChangesProvider);
      final all = <IndexedMedia>[];
      var offset = 0;
      while (offset < 10000) {
        final page = await repository.episodes(
          key.series,
          seasonNumber: key.season,
          offset: offset,
        );
        all.addAll(page.items);
        if (page.items.isEmpty || all.length >= page.total) break;
        offset += page.items.length;
      }
      return List.unmodifiable(all);
    }, retry: (_, _) => null);

final shareTextServiceProvider = Provider<ShareTextService>(
  (_) => const PlatformShareTextService(),
);

typedef IosDetailActions = ({
  Future<int> Function(MediaIdentity id, bool watched) markWatched,
  Future<void> Function(MediaIdentity id, bool favorite) setFavorite,
  Future<void> Function(MediaIdentity id, bool watchlist) setWatchlist,
});

/// Shared mutations used by the iOS detail page. Keeping them behind one
/// provider lets widget and integration tests exercise the UI without a server.
final iosDetailActionsProvider = Provider<IosDetailActions>((ref) {
  return (
    markWatched: (id, watched) async {
      final failed = await ref.read(embyConnectionProvider).markPlayed([
        id,
      ], watched);
      ref.invalidate(playbackRecordProvider(id));
      return failed;
    },
    setFavorite: (id, favorite) async {
      await ref.read(embyConnectionProvider).setFavorite(id, favorite);
      ref.invalidate(videoPreferencesProvider(id));
    },
    setWatchlist: (id, listed) async {
      await ref
          .read(videoPreferencesRepositoryProvider)
          .setWatchlist(id, listed);
      ref.invalidate(videoPreferencesProvider(id));
    },
  );
});
