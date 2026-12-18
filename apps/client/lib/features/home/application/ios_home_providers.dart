import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/ios_server_backend.dart';
import '../../sources/application/source_providers.dart';
import '../domain/home_recommendation.dart';
import '../domain/home_snapshot.dart';
import 'home_providers.dart';

/// Currently selected remote library on iOS. Kept in memory for the session;
/// when it is null or no longer present, the first remote source is used.
final iosActiveSourceIdProvider = NotifierProvider<IosActiveSourceId, String?>(
  IosActiveSourceId.new,
);

class IosActiveSourceId extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;
}

final iosActiveSourceProvider = Provider.autoDispose<MediaSource?>((ref) {
  final sources =
      ref.watch(iosRemoteSourcesProvider).value ?? const <MediaSource>[];
  if (sources.isEmpty) return null;
  final selected = ref.watch(iosActiveSourceIdProvider);
  return sources.firstWhere(
    (source) => source.id == selected,
    orElse: () => sources.first,
  );
});

/// Recommendation board scoped to the active iOS library.
///
/// Scoring, day seed, de-duplication and ordering stay in the shared
/// [HomeRecommendationPolicy]; only the source scope is narrowed so every
/// library has its own hero carousel and recommendation rows.
final iosHomeActiveRecommendationProvider =
    FutureProvider.autoDispose<HomeRecommendation>((ref) async {
      final source = ref.watch(iosActiveSourceProvider);
      if (source == null) return const HomeRecommendation();
      final candidates = await ref.watch(
        homeRecommendationCandidatesProvider(source.id).future,
      );
      final threshold = await ref.watch(homeThresholdProvider.future);
      final page = await _tryContinuePage(ref, source.id);
      final offline =
          ref.watch(homeOfflineIDsProvider).value ??
          const <MediaIdentity>{};
      return HomeRecommendationPolicy.build(
        candidates,
        now: ref.watch(homeDateProvider),
        threshold: threshold,
        playbackSignals: page,
        offline: offline,
      );
    }, retry: (_, _) => null);

Future<List<HomeVideo>> _tryContinuePage(Ref ref, String sourceId) async {
  try {
    final page = await ref.watch(
      homeVideoPageProvider((
        sourceId: sourceId,
        collection: HomeCollection.continueWatching,
        offset: 0,
      )).future,
    );
    return page.items;
  } catch (_) {
    // Errors surface through the continue-watching row itself.
    return const [];
  }
}

/// iOS home collection rows restricted to the active remote library.
final iosHomeCollectionProvider = Provider.autoDispose
    .family<HomeCollectionState, HomeCollection>((ref, collection) {
      final source = ref.watch(iosActiveSourceProvider);
      if (source == null) return const HomeCollectionState();
      if (collection.usesRecommendations) {
        final board = ref.watch(iosHomeActiveRecommendationProvider);
        final value = board.value;
        final items = switch (collection) {
          HomeCollection.seriesRecommendations => value?.series,
          HomeCollection.highRated => value?.highRated,
          HomeCollection.recentSeries => value?.recentSeries,
          _ => null,
        };
        return HomeCollectionState(
          items: items ?? const <HomeVideo>[],
          loading: board.isLoading,
          errors: board.hasError
              ? {'recommendation': sourceErrorMessage(board.error!)}
              : const {},
        );
      }
      final page = ref.watch(
        homeVideoPageProvider((
          sourceId: source.id,
          collection: collection,
          offset: 0,
        )),
      );
      final items = page.value?.items
              .where((video) => video.belongsTo(source))
              .toList(growable: false) ??
          const <HomeVideo>[];
      return HomeCollectionState(
        items: items,
        loading: page.isLoading,
        partial: source.kind.isRemoteVideoSource && source.lastScan == null,
        errors: page.hasError
            ? {
                source.id:
                    '${source.name}：${sourceErrorMessage(page.error!)}',
              }
            : const {},
      );
    });
