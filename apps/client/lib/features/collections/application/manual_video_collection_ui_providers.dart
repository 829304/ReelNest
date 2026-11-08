import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/data/home_search_worker.dart';
import '../../sources/domain/emby_library.dart';
import '../../sources/application/emby_providers.dart';
import 'manual_video_collection_providers.dart';

typedef ManualVideoCollectionLibraryQuery = ({
  String collectionId,
  VideoLibrarySettings settings,
  bool collectionOrder,
});

final manualVideoCollectionLibraryProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, ManualVideoCollectionLibraryQuery>((
      ref,
      query,
    ) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      final videos = await ref.watch(
        manualVideoCollectionEntriesProvider(query.collectionId).future,
      );
      cancellation.check();
      var entries = videos.map((video) => video.entry).toList(growable: false);
      if (query.settings.cachedOnly) {
        final cached = (await ref.watch(embyCachedVideosProvider.future))
            .map((entry) => entry.identity)
            .toSet();
        cancellation.check();
        entries = entries
            .where((entry) => cached.contains(entry.item.identity))
            .toList(growable: false);
      }
      final threshold = await ref.watch(homeThresholdProvider.future);
      cancellation.check();
      if (entries.length > 180) {
        return runHomeSearchWorker(
          () => filterVideoLibrary(
            entries,
            query.settings,
            threshold,
            preserveOrder: query.collectionOrder,
          ),
          cancellation,
        );
      }
      return filterVideoLibrary(
        entries,
        query.settings,
        threshold,
        preserveOrder: query.collectionOrder,
      );
    }, retry: (_, _) => null);
