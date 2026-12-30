import '../../../domain/media_order.dart';
import '../../../domain/media_source.dart';

enum VideoEndAction {
  nextEpisode('自动下一集'),
  holdLastFrame('停在结尾'),
  closeWindow('关闭窗口');

  const VideoEndAction(this.label);
  final String label;
}

/// AppState.videoQueueItems and MediaHierarchyPolicy. The autoplay queue is a
/// suffix, whereas manual adjacency uses all siblings and never wraps.
class VideoQueue {
  const VideoQueue({
    this.sequence = const [],
    this.items = const [],
    List<IndexedMedia>? directoryItems,
  }) : directoryItems = directoryItems ?? items;
  final List<IndexedMedia> sequence;
  final List<IndexedMedia> items;

  /// Manual selection includes earlier siblings, never unrelated root movies.
  final List<IndexedMedia> directoryItems;

  factory VideoQueue.forItem(IndexedMedia current, List<IndexedMedia> library) {
    final parent = current.parentId;
    final hasParent =
        parent != null &&
        library.any(
          (i) =>
              i.identity.sourceId == current.identity.sourceId &&
              i.identity.localId == parent &&
              i.isSeries,
        );
    final sequence = hasParent
        ? (library
              .where(
                (i) =>
                    i.identity.sourceId == current.identity.sourceId &&
                    i.parentId == parent &&
                    i.filePath != null,
              )
              .toList()
            ..sort(_compareEpisodes))
        : (library
              .where(
                (i) =>
                    i.parentId == null &&
                    i.filePath != null &&
                    i.type != 'music' &&
                    i.type != 'photo',
              )
              .toList()
            ..sort(
              (a, b) => (b.updatedAt ?? b.modified).compareTo(
                a.updatedAt ?? a.modified,
              ),
            ));
    final index = sequence.indexWhere((i) => i.identity == current.identity);
    final siblings = List<IndexedMedia>.unmodifiable(sequence);
    return VideoQueue(
      sequence: siblings,
      directoryItems: hasParent && index >= 0 ? siblings : null,
      items: List.unmodifiable(
        hasParent && index >= 0 ? sequence.sublist(index) : [current],
      ),
    );
  }

  IndexedMedia? adjacent(MediaIdentity current, int direction) {
    final index = sequence.indexWhere((i) => i.identity == current);
    if (index < 0) return null;
    final target = index + (direction < 0 ? -1 : 1);
    return target < 0 || target >= sequence.length ? null : sequence[target];
  }

  static int _compareEpisodes(IndexedMedia a, IndexedMedia b) {
    final order = compareEpisodeNumbers(a, b);
    return order == 0 ? libraryTitleCompare(a.title, b.title) : order;
  }
}
