import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/emby_library_providers.dart';
import '../../sources/application/ios_server_backend.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/application/video_library_filter_worker.dart';
import '../../sources/domain/emby_library.dart';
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
          ref.watch(homeOfflineIDsProvider).value ?? const <MediaIdentity>{};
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

/// iOS home media-library projection: recently updated items across the active
/// source plus one scoped row per selected media library (non-music). Uses the
/// shared snapshot/filter rules and never mutates the index.
typedef IosHomeLibrarySection = ({
  String id,
  String name,
  List<HomeVideo> items,
});

class IosHomeLibraryData {
  const IosHomeLibraryData({
    this.recent = const <HomeVideo>[],
    this.sections = const <IosHomeLibrarySection>[],
  });
  final List<HomeVideo> recent;
  final List<IosHomeLibrarySection> sections;
  static const empty = IosHomeLibraryData();
}

final iosHomeLibraryDataProvider =
    FutureProvider.autoDispose<IosHomeLibraryData>((ref) async {
      final source = ref.watch(iosActiveSourceProvider);
      if (source == null) return IosHomeLibraryData.empty;
      final snapshot = await ref.watch(
        embyVideoSnapshotProvider(source.id).future,
      );
      if (!ref.mounted) throw const ScanCancelled();
      final threshold = await ref.watch(homeThresholdProvider.future);
      if (!ref.mounted) throw const ScanCancelled();
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      HomeVideo toVideo(VideoLibraryEntry entry) => HomeVideo(
        source: source,
        entry: entry,
        favorite: entry.localFavorite,
        genres: entry.genres,
      );
      const recentSettings = VideoLibrarySettings(
        sort: VideoLibrarySort.recentlyUpdated,
      );
      List<HomeVideo> limited(List<VideoLibraryEntry> entries) =>
          entries.take(12).map(toVideo).toList(growable: false);

      final recent = await filterLibraryEntries(
        snapshot.scope((
          sourceId: source.id,
          section: EmbyVideoSection.videos,
          libraryId: null,
        )),
        recentSettings,
        threshold,
        cancellation,
      );
      final selected = source.options.selectedEmbyLibraryIDs.toSet();
      final sections = <IosHomeLibrarySection>[];
      for (final library in snapshot.libraries) {
        if (library.collectionType?.toLowerCase() == 'music') continue;
        if (selected.isNotEmpty && !selected.contains(library.id)) continue;
        cancellation.check();
        final scoped = snapshot.scope((
          sourceId: source.id,
          section: EmbyVideoSection.videos,
          libraryId: library.id,
        ));
        if (scoped.isEmpty) continue;
        final entries = await filterLibraryEntries(
          scoped,
          recentSettings,
          threshold,
          cancellation,
        );
        if (entries.isEmpty) continue;
        sections.add((
          id: library.id,
          name: library.name,
          items: limited(entries),
        ));
      }
      return IosHomeLibraryData(
        recent: limited(recent),
        sections: List.unmodifiable(sections),
      );
    }, retry: (_, _) => null);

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
      final items =
          page.value?.items
              .where((video) => video.belongsTo(source))
              .toList(growable: false) ??
          const <HomeVideo>[];
      return HomeCollectionState(
        items: items,
        loading: page.isLoading,
        partial: source.kind.isRemoteVideoSource && source.lastScan == null,
        errors: page.hasError
            ? {source.id: '${source.name}：${sourceErrorMessage(page.error!)}'}
            : const {},
      );
    });
