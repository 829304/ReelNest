import '../../../domain/media_source.dart';

class MetadataHistory {
  const MetadataHistory({required this.recordCount, required this.batches});

  final int recordCount;
  final List<MetadataCorrectionBatch> batches;
}

class MetadataCorrectionBatch {
  const MetadataCorrectionBatch({
    required this.id,
    required this.identity,
    required this.title,
    required this.sourceLabel,
    required this.createdAt,
    required this.fields,
    required this.canUndo,
  });

  final int id;
  final MediaIdentity identity;
  final String title;
  final String sourceLabel;
  final DateTime createdAt;
  final List<String> fields;
  final bool canUndo;
}

enum MetadataCorrectionOrigin {
  tmdbMatch('TMDB 匹配'),
  metadataSupplement('元数据补充'),
  musicIndex('音乐标签编辑'),
  musicFile('音乐标签写回'),
  manual('手动修改');

  const MetadataCorrectionOrigin(this.label);
  final String label;
}
