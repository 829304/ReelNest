import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/data/home_repository.dart';
import '../../home/data/home_search_worker.dart';
import '../../home/domain/home_snapshot.dart';
import '../../playback/data/playback_repository.dart';
import '../data/source_repository.dart';
import '../domain/emby_library.dart';
import 'emby_providers.dart';
import 'source_providers.dart';

typedef LocalVideoLibraryQuery = ({
  String sourceId,
  VideoLibrarySettings settings,
});

/// Full top-level local/URL projection used by LibraryView controls. The home
/// repository already performs the bounded SQL read and preference joins, so
/// search/sort never depends on which poster pages happened to be visible.
final localVideoLibraryResultsProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, LocalVideoLibraryQuery>((
      ref,
      query,
    ) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      final sources = ref.watch(sourceRepositoryProvider);
      final source = await sources.source(query.sourceId, includeCounts: false);
      cancellation.check();
      final List<HomeVideo> videos = HomeRepository.accepts(source)
          ? await ref.watch(
              homeRecommendationCandidatesProvider(query.sourceId).future,
            )
          : const <HomeVideo>[];
      cancellation.check();
      final threshold = await ref.watch(homeThresholdProvider.future);
      cancellation.check();
      List<VideoLibraryEntry> entries = HomeRepository.accepts(source)
          ? videos.map((video) => video.entry).toList(growable: false)
          : await _fallbackEntries(sources, source, cancellation);
      if (query.settings.cachedOnly) {
        final cached = await ref.watch(embyCachedVideosProvider.future);
        cancellation.check();
        final identities = cached.map((entry) => entry.identity).toSet();
        final parents = <String>{};
        for (final video in videos) {
          final id = video.item.identity;
          if (identities.contains(id) && video.item.parentId != null) {
            parents.add(video.item.parentId!);
          }
        }
        entries = entries
            .where(
              (entry) =>
                  identities.contains(entry.item.identity) ||
                  parents.contains(entry.item.identity.localId),
            )
            .toList(growable: false);
      }
      if (entries.length > 180) {
        return runHomeSearchWorker(
          () => filterVideoLibrary(entries, query.settings, threshold),
          cancellation,
        );
      }
      return filterVideoLibrary(entries, query.settings, threshold);
    });

/// Music/private sources are retained until their dedicated modules take over.
/// They deliberately stay out of HomeRepository's public-video projection.
Future<List<VideoLibraryEntry>> _fallbackEntries(
  SourceRepository sources,
  MediaSource source,
  ScanCancellation cancellation,
) async {
  final items = <IndexedMedia>[];
  var offset = 0;
  while (true) {
    final page = await sources.browse(
      source.id,
      offset: offset,
      limit: 200,
      topLevelOnly: true,
    );
    cancellation.check();
    items.addAll(page.items);
    offset += page.items.length;
    if (offset >= page.total || page.items.isEmpty) break;
  }
  final records = await PlaybackRepository(sources.database)
      .readMany(items.map((item) => item.identity));
  cancellation.check();
  return [
    for (final item in items)
      VideoLibraryEntry(
        item: item,
        record: records[item.identity]!,
        createdAt: item.modified,
        searchTerms: [item.title, item.originalTitle, item.overview],
      ),
  ];
}
