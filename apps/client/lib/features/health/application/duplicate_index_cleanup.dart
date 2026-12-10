import '../../../domain/library_health.dart';
import '../../../domain/media_source.dart';
import '../../sources/data/source_repository.dart';
import '../domain/video_health_evaluator.dart';

/// The health result authorizes removal of the displayed group only.
class DuplicateIndexCleanup {
  const DuplicateIndexCleanup(this.repository, this.evaluator);

  final SourceRepository repository;
  final VideoHealthEvaluator evaluator;

  static const _stale = SourceFailure('疑似重复条目已变化，请重新检测后再操作。');

  Future<int> remove({
    required LibraryHealthSnapshot snapshot,
    required List<IndexedMedia> group,
    required MediaIdentity keeping,
  }) async {
    final groupKey = duplicateIssueKey(group);
    final displayed = snapshot.duplicates
        .where((items) => duplicateIssueKey(items) == groupKey)
        .firstOrNull;
    if (!snapshot.evaluationComplete ||
        displayed == null ||
        displayed.length < 2 ||
        !displayed.any((item) => item.identity == keeping)) {
      throw _stale;
    }
    final requested = {
      for (final item in displayed)
        if (item.identity != keeping) item.identity,
    };
    final expected = _descendants(snapshot.inventory.items, requested);
    final previousSources = {
      for (final source in snapshot.configurationSources) source.id: source,
    };

    await repository.removeIndexedItems(
      requested,
      revalidate: (selected) async {
        final current = await repository.localDuplicateInventory(
          displayed.first,
        );
        final matching = evaluator.matchingDuplicates(current, displayed.first);
        final byId = {for (final item in displayed) item.identity: item};
        final currentSources = {
          for (final source in current.sources) source.id: source,
        };
        if (duplicateIssueKey(matching) != groupKey ||
            matching.any(
              (item) =>
                  !_sameItem(byId[item.identity], item) ||
                  !_sameRoot(
                    previousSources[item.identity.sourceId],
                    currentSources[item.identity.sourceId],
                  ),
            ) ||
            selected.length != expected.length ||
            selected.any((item) => !_sameItem(expected[item.identity], item))) {
          throw _stale;
        }
      },
    );
    return requested.length;
  }

  Map<MediaIdentity, IndexedMedia> _descendants(
    List<IndexedMedia> items,
    Set<MediaIdentity> roots,
  ) {
    final sources = roots.map((id) => id.sourceId).toSet();
    final byId = <MediaIdentity, IndexedMedia>{};
    final children = <MediaIdentity, List<MediaIdentity>>{};
    for (final item in items) {
      final sourceId = item.identity.sourceId;
      if (!sources.contains(sourceId)) continue;
      byId[item.identity] = item;
      if (item.parentId case final parent?) {
        (children[(sourceId: sourceId, localId: parent)] ??= []).add(
          item.identity,
        );
      }
    }

    final result = <MediaIdentity, IndexedMedia>{};
    final pending = roots.toList();
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (result.containsKey(id)) continue;
      final item = byId[id];
      if (item == null) throw _stale;
      result[id] = item;
      pending.addAll(children[id] ?? const []);
    }
    return result;
  }

  bool _sameRoot(MediaSource? previous, MediaSource? current) =>
      previous != null &&
      current != null &&
      previous.kind == current.kind &&
      previous.location == current.location &&
      previous.accessIdentity == current.accessIdentity &&
      previous.mediaType == current.mediaType &&
      previous.options.includeInHealthCheck ==
          current.options.includeInHealthCheck;

  bool _sameItem(IndexedMedia? previous, IndexedMedia current) =>
      previous != null &&
      previous.title == current.title &&
      previous.type == current.type &&
      previous.year == current.year &&
      previous.modified == current.modified &&
      previous.bytes == current.bytes &&
      previous.parentId == current.parentId &&
      previous.isSeries == current.isSeries &&
      previous.seriesDirectory == current.seriesDirectory &&
      previous.seasonNumber == current.seasonNumber &&
      previous.episodeNumber == current.episodeNumber;
}
