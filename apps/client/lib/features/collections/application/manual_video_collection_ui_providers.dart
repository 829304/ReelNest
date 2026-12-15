import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/video_library.dart';
import 'collection_library_filter.dart';
import 'manual_video_collection_providers.dart';

typedef ManualVideoCollectionLibraryQuery = ({
  String collectionId,
  VideoLibrarySettings settings,
  bool collectionOrder,
});

final manualVideoCollectionLibraryProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, ManualVideoCollectionLibraryQuery>(
      (ref, query) => filterCollectionLibrary(
        ref,
        load: () => ref.watch(
          manualVideoCollectionEntriesProvider(query.collectionId).future,
        ),
        settings: query.settings,
        preserveOrder: query.collectionOrder,
      ),
      retry: (_, _) => null,
    );
