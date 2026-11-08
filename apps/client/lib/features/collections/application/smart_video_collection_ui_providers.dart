import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/data/home_search_worker.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/domain/emby_library.dart';
import 'smart_video_collection_providers.dart';

typedef SmartVideoCollectionLibraryQuery = ({
  String collectionId,
  VideoLibrarySettings settings,
});

final smartVideoCollectionLibraryProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, SmartVideoCollectionLibraryQuery>((
      ref,
      query,
    ) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      final videos = await ref.watch(
        smartVideoCollectionEntriesProvider(query.collectionId).future,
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
          () => filterVideoLibrary(entries, query.settings, threshold),
          cancellation,
        );
      }
      return filterVideoLibrary(entries, query.settings, threshold);
    }, retry: (_, _) => null);
