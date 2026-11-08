import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../home/application/home_providers.dart';
import '../../home/data/home_repository.dart';
import '../../home/data/home_search_worker.dart';
import '../domain/emby_library.dart';
import 'emby_providers.dart';
import 'source_providers.dart';

/// Public, top-level video sections in the original sidebar order.
enum PublicVideoCategory {
  movies(SourceMediaType.movie),
  tvShows(SourceMediaType.tvShow),
  anime(SourceMediaType.anime),
  documentaries(SourceMediaType.documentary),
  variety(SourceMediaType.variety),
  homeVideos(SourceMediaType.homeVideo),
  other(SourceMediaType.other);

  const PublicVideoCategory(this.mediaType);
  final SourceMediaType mediaType;

  String get label => mediaType.label;
}

final publicVideoCategoriesProvider = FutureProvider<List<PublicVideoCategory>>(
  (ref) async {
    watchPublicVideoIndex(ref);
    final types = await ref
        .watch(homeRepositoryProvider)
        .publicTopLevelVideoTypes();
    return PublicVideoCategory.values
        .where((category) => types.contains(category.mediaType.storageValue))
        .toList(growable: false);
  },
  retry: (_, _) => null,
);

typedef PublicVideoLibraryQuery = ({
  PublicVideoCategory category,
  VideoLibrarySettings settings,
});

final publicVideoDetailAccessProvider = FutureProvider.autoDispose
    .family<void, ({PublicVideoCategory category, MediaIdentity identity})>((
      ref,
      query,
    ) {
      final repository = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select(
          (_) => repository.sourceContentRevision(query.identity.sourceId),
        ),
      );
      return ref
          .watch(homeRepositoryProvider)
          .ensurePublicCategoryMedia(query.category.mediaType, query.identity);
    }, retry: (_, _) => null);

final publicVideoLibraryResultsProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, PublicVideoLibraryQuery>((
      ref,
      query,
    ) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      var entries = await ref.watch(
        publicVideoCategoryEntriesProvider(query.category).future,
      );
      cancellation.check();
      final threshold = await ref.watch(homeThresholdProvider.future);
      cancellation.check();
      final settings = query.settings;
      if (settings.cachedOnly) {
        final cached = (await ref.watch(embyCachedVideosProvider.future))
            .map((entry) => entry.identity)
            .toSet();
        cancellation.check();
        entries = entries
            .where((entry) => cached.contains(entry.item.identity))
            .toList(growable: false);
      }
      if (entries.length > 180) {
        return runHomeSearchWorker(
          () => filterVideoLibrary(entries, settings, threshold),
          cancellation,
        );
      }
      return filterVideoLibrary(entries, settings, threshold);
    }, retry: (_, _) => null);

final publicVideoCategoryEntriesProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, PublicVideoCategory>((ref, category) {
      watchPublicVideoIndex(ref, includePreferences: true);
      return ref
          .watch(homeRepositoryProvider)
          .publicCategoryEntries(category.mediaType);
    }, retry: (_, _) => null);

void watchPublicVideoIndex(Ref ref, {bool includePreferences = false}) {
  final repository = ref.watch(sourceRepositoryProvider);
  final sources =
      ref.watch(sidebarSourcesProvider).value ?? const <MediaSource>[];
  final ids = [
    for (final source in sources)
      if (!source.kind.isRemoteVideoSource && HomeRepository.accepts(source))
        source.id,
  ];
  ref.watch(
    sourceChangesProvider.select(
      (_) => (
        repository.globalContentRevision,
        ids
            .map(
              (id) => includePreferences
                  ? repository.sourceViewRevision(id)
                  : repository.sourceContentRevision(id),
            )
            .join(';'),
      ),
    ),
  );
  if (includePreferences) {
    ref.watch(
      homePlaybackRevisionsProvider.select(
        (revisions) => ids.map((id) => revisions[id] ?? 0).join(';'),
      ),
    );
  }
}
