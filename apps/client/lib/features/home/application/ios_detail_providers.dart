import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../platform/share_text.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../playback/application/playback_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../domain/home_snapshot.dart';

/// Root item for the iOS detail page.
///
/// Continue-watching and recently-played cards can be episodes. The detail
/// page shows their parent series when it can be resolved, falling back to the
/// original episode if the parent is no longer available.
final iosDetailRootProvider = FutureProvider.autoDispose
    .family<IndexedMedia, HomeVideo>((ref, video) async {
      ref.watch(sourceChangesProvider);
      final item = video.item;
      if (item.type != 'episode' || item.parentId == null) return item;
      try {
        return await ref
            .watch(sourceRepositoryProvider)
            .media((sourceId: item.identity.sourceId, localId: item.parentId!));
      } catch (_) {
        return item;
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
      final failed = await ref
          .read(embyConnectionProvider)
          .markPlayed([id], watched);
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
