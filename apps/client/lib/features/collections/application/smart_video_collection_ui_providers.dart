import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/video_library.dart';
import 'collection_library_filter.dart';
import 'smart_video_collection_providers.dart';

typedef SmartVideoCollectionLibraryQuery = ({
  String collectionId,
  VideoLibrarySettings settings,
});

final smartVideoCollectionLibraryProvider = FutureProvider.autoDispose
    .family<List<VideoLibraryEntry>, SmartVideoCollectionLibraryQuery>(
      (ref, query) => filterCollectionLibrary(
        ref,
        load: () => ref.watch(
          smartVideoCollectionEntriesProvider(query.collectionId).future,
        ),
        settings: query.settings,
        preserveOrder: false,
      ),
      retry: (_, _) => null,
    );
