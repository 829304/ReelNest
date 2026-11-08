import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';

enum ManualVideoCollectionMove { moveToTop, moveUp, moveDown, moveToBottom }

class ManualVideoCollection {
  const ManualVideoCollection({
    required this.id,
    required this.name,
    required this.itemIds,
    required this.showOnHome,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id, name;
  final List<MediaIdentity> itemIds;
  final bool showOnHome;
  final DateTime createdAt, updatedAt;

  List<MediaIdentity> reorderedItemIds(
    Iterable<MediaIdentity> moving,
    ManualVideoCollectionMove move,
  ) {
    final selected = moving.toSet();
    switch (move) {
      case ManualVideoCollectionMove.moveToTop:
        return [
          ...itemIds.where(selected.contains),
          ...itemIds.where((id) => !selected.contains(id)),
        ];
      case ManualVideoCollectionMove.moveToBottom:
        return [
          ...itemIds.where((id) => !selected.contains(id)),
          ...itemIds.where(selected.contains),
        ];
      case ManualVideoCollectionMove.moveUp:
      case ManualVideoCollectionMove.moveDown:
        final result = itemIds.toList();
        final up = move == ManualVideoCollectionMove.moveUp;
        final step = up ? 1 : -1;
        for (
          var index = up ? 1 : result.length - 2;
          index >= 0 && index < result.length;
          index += step
        ) {
          final neighbor = index - step;
          final item = result[index];
          if (selected.contains(item) && !selected.contains(result[neighbor])) {
            result[index] = result[neighbor];
            result[neighbor] = item;
          }
        }
        return result;
    }
  }
}

/// Fast menu visibility check. The repository also verifies index membership
/// and private ancestors before accepting or presenting an item.
bool canAddToManualVideoCollection(MediaSource source, IndexedMedia item) =>
    source.id == item.identity.sourceId &&
    (source.kind.isFileSource || source.kind == MediaSourceKind.url) &&
    !const {
      SourceMediaType.music,
      SourceMediaType.photo,
      SourceMediaType.privateCollection,
    }.contains(source.mediaType) &&
    !const {
      'music',
      'photo',
      'private',
      'privateCollection',
    }.contains(item.type);
