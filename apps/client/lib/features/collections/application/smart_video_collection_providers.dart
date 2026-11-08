import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/data/home_repository.dart';
import '../../home/data/home_search_worker.dart';
import '../../home/domain/home_snapshot.dart';
import '../../sources/application/source_providers.dart';
import '../data/smart_video_collection_repository.dart';
import '../domain/smart_video_collection.dart';

export '../domain/smart_video_collection.dart';

final smartVideoCollectionRepositoryProvider =
    Provider<SmartVideoCollectionRepository>((ref) {
      final repository = SmartVideoCollectionRepository(
        ref.watch(sourceRepositoryProvider).database,
      );
      ref.onDispose(() => unawaited(repository.close()));
      return repository;
    });
final _smartCollectionChangesProvider = StreamProvider<int>(
  (ref) => ref.watch(smartVideoCollectionRepositoryProvider).changes,
);

final smartVideoCollectionsProvider =
    FutureProvider<List<SmartVideoCollection>>((ref) {
      ref.watch(_smartCollectionChangesProvider);
      return ref.watch(smartVideoCollectionRepositoryProvider).list();
    }, retry: (_, _) => null);

/// One shared public projection across every open smart collection. It reuses
/// the home source projections and never starts a scan or server request.
final _smartCandidatesProvider = FutureProvider.autoDispose<List<HomeVideo>>((
  ref,
) async {
  final sources = await ref.watch(sidebarSourcesProvider.future);
  if (!ref.mounted) throw const ScanCancelled();
  final futures = [
    for (final source in sources.where(HomeRepository.accepts))
      ref.watch(homeRecommendationCandidatesProvider(source.id).future),
  ];
  final groups = await Future.wait(futures);
  return [for (final group in groups) ...group];
}, retry: (_, _) => null);

final smartVideoCollectionRulePreviewProvider = FutureProvider.autoDispose
    .family<List<HomeVideo>, SmartVideoCollection>((ref, definition) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      ref.watch(homeDateProvider);
      final videos = await ref.watch(_smartCandidatesProvider.future);
      cancellation.check();
      final threshold = await ref.watch(homeThresholdProvider.future);
      cancellation.check();
      final now = DateTime.now();
      final result = await _evaluate(
        definition,
        videos,
        threshold,
        now,
        cancellation,
      );
      cancellation.check();
      _scheduleExpiry(ref, definition, result, now);
      return result;
    }, retry: (_, _) => null);

final smartVideoCollectionEntriesProvider = FutureProvider.autoDispose
    .family<List<HomeVideo>, String>((ref, id) async {
      final collections = await ref.watch(smartVideoCollectionsProvider.future);
      if (!ref.mounted) throw const ScanCancelled();
      final definition = collections
          .where((collection) => collection.id == id)
          .firstOrNull;
      if (definition == null) throw const SourceFailure('此智能集合已删除。');
      return ref.watch(
        smartVideoCollectionRulePreviewProvider(definition).future,
      );
    }, retry: (_, _) => null);

final smartVideoCollectionPreviewsProvider = FutureProvider.autoDispose
    .family<Map<String, List<HomeVideo>>, ({bool publishedOnly, int limit})>((
      ref,
      query,
    ) async {
      if (query.limit <= 0) return {};
      final definitions = await ref.watch(smartVideoCollectionsProvider.future);
      if (!ref.mounted) throw const ScanCancelled();
      final selected = definitions
          .where((definition) => !query.publishedOnly || definition.showOnHome)
          .toList();
      final results = await Future.wait([
        for (final definition in selected)
          ref.watch(smartVideoCollectionEntriesProvider(definition.id).future),
      ]);
      return {
        for (var index = 0; index < selected.length; index++)
          selected[index].id: results[index]
              .take(query.limit)
              .toList(growable: false),
      };
    }, retry: (_, _) => null);

final smartVideoCollectionEntryAccessProvider = FutureProvider.autoDispose
    .family<void, ({String collectionId, MediaIdentity identity})>((
      ref,
      query,
    ) async {
      final sources = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select(
          (_) => sources.sourceViewRevision(query.identity.sourceId),
        ),
      );
      ref.watch(
        homePlaybackRevisionsProvider.select(
          (values) => values[query.identity.sourceId],
        ),
      );
      ref.watch(homeDateProvider);
      final collections = await ref.watch(smartVideoCollectionsProvider.future);
      if (!ref.mounted) throw const ScanCancelled();
      final definition = collections
          .where((collection) => collection.id == query.collectionId)
          .firstOrNull;
      if (definition == null) throw const SourceFailure('此智能集合已删除。');
      final candidate = await ref
          .watch(homeRepositoryProvider)
          .smartCollectionCandidate(query.identity);
      if (!ref.mounted) throw const ScanCancelled();
      final threshold = await ref.watch(homeThresholdProvider.future);
      if (!ref.mounted) throw const ScanCancelled();
      final now = DateTime.now();
      if (!definition.matches(
        candidate,
        watchedThreshold: threshold,
        now: now,
      )) {
        throw const SourceFailure('此视频已不符合当前智能集合规则。');
      }
      _scheduleExpiry(ref, definition, [candidate], now);
    }, retry: (_, _) => null);

void _scheduleExpiry(
  Ref ref,
  SmartVideoCollection definition,
  List<HomeVideo> matches,
  DateTime now,
) {
  final expiry = definition.nextExpiry(matches, now);
  if (expiry == null) return;
  final timer = Timer(expiry.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
}

Future<List<HomeVideo>> _evaluate(
  SmartVideoCollection definition,
  List<HomeVideo> videos,
  double threshold,
  DateTime now,
  ScanCancellation cancellation,
) {
  List<HomeVideo> filter() {
    final result = videos
        .where(
          (video) =>
              definition.matches(video, watchedThreshold: threshold, now: now),
        )
        .toList();
    result.sort((a, b) {
      final date = (b.item.updatedAt ?? b.item.modified).compareTo(
        a.item.updatedAt ?? a.item.modified,
      );
      if (date != 0) return date;
      final source = a.item.identity.sourceId.compareTo(
        b.item.identity.sourceId,
      );
      return source != 0
          ? source
          : a.item.identity.localId.compareTo(b.item.identity.localId);
    });
    return result;
  }

  cancellation.check();
  return videos.length > 180
      ? runHomeSearchWorker(filter, cancellation)
      : Future.value(filter());
}
