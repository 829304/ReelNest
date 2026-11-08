import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/domain/home_snapshot.dart';
import '../../sources/application/public_video_library_providers.dart';
import '../../sources/application/source_providers.dart';
import '../data/manual_video_collection_repository.dart';
import '../domain/manual_video_collection.dart';

export '../domain/manual_video_collection.dart';

final manualVideoCollectionRepositoryProvider =
    Provider<ManualVideoCollectionRepository>((ref) {
      final repository = ManualVideoCollectionRepository(
        ref.watch(sourceRepositoryProvider).database,
      );
      ref.onDispose(() => unawaited(repository.close()));
      return repository;
    });

final _manualCollectionChanges = StreamProvider<int>(
  (ref) => ref.watch(manualVideoCollectionRepositoryProvider).changes,
);

final manualVideoCollectionsProvider =
    FutureProvider<List<ManualVideoCollection>>((ref) {
      ref.watch(_manualCollectionChanges);
      watchPublicVideoIndex(ref);
      return ref.watch(manualVideoCollectionRepositoryProvider).list();
    }, retry: (_, _) => null);

final manualVideoCollectionEntriesProvider = FutureProvider.autoDispose
    .family<List<HomeVideo>, String>((ref, id) async {
      ref.watch(_manualCollectionChanges);
      watchPublicVideoIndex(ref, includePreferences: true);
      final groups = await ref
          .watch(homeRepositoryProvider)
          .manualCollectionCards(collectionId: id);
      return groups[id] ?? const [];
    }, retry: (_, _) => null);

final manualVideoCollectionPreviewsProvider = FutureProvider.autoDispose
    .family<Map<String, List<HomeVideo>>, ({bool publishedOnly, int limit})>((
      ref,
      query,
    ) {
      ref.watch(_manualCollectionChanges);
      watchPublicVideoIndex(ref, includePreferences: query.publishedOnly);
      return ref
          .watch(homeRepositoryProvider)
          .manualCollectionCards(
            publishedOnly: query.publishedOnly,
            limit: query.limit,
          );
    }, retry: (_, _) => null);

final manualVideoCollectionEntryAccessProvider = FutureProvider.autoDispose
    .family<void, ({String collectionId, MediaIdentity identity})>((
      ref,
      query,
    ) {
      ref.watch(_manualCollectionChanges);
      final sources = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select(
          (_) => sources.sourceContentRevision(query.identity.sourceId),
        ),
      );
      return ref
          .watch(manualVideoCollectionRepositoryProvider)
          .ensureEntry(query.collectionId, query.identity);
    }, retry: (_, _) => null);
