import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../domain/manual_video_collection.dart';

/// Both edits and projections use the same eligibility rules. An episode may
/// be public in its own right, so inspect the ancestor chain without scanning
/// all descendants of every private item in the index.
const manualCollectionMediaScope = '''
  src.kind IN ('localFolder','removableDrive','mountedNas','networkDevice','url')
  AND src.media_type NOT IN ('music','photo','private','privateCollection')
  AND m.type NOT IN ('music','photo','private','privateCollection')
  AND NOT EXISTS (
    WITH RECURSIVE ancestry(local_id,parent_id,type) AS (
      SELECT local_id,parent_id,type FROM media
      WHERE source_id=m.source_id AND local_id=m.parent_id
      UNION
      SELECT parent.local_id,parent.parent_id,parent.type FROM ancestry child
      CROSS JOIN media parent ON parent.source_id=m.source_id AND parent.local_id=child.parent_id
    ) SELECT 1 FROM ancestry WHERE type IN ('music','photo','private','privateCollection')
  )''';

class ManualVideoCollectionRepository {
  ManualVideoCollectionRepository(this.database);

  final LibraryDatabase database;
  final _changes = StreamController<int>.broadcast();
  int _revision = 0;
  Stream<int> get changes => _changes.stream;
  Future<void> close() => _changes.close();

  Future<List<ManualVideoCollection>> list() => database.transaction(() async {
    final rows = await database.customSelect('''
      SELECT * FROM video_manual_collections
      ORDER BY updated_at DESC, name COLLATE NOCASE, id
    ''').get();
    if (rows.isEmpty) return [];
    final members = await database.customSelect('''
      SELECT collection_id, source_id, local_id FROM video_manual_collection_items
      ORDER BY collection_id, position
    ''').get();
    final grouped = <String, List<MediaIdentity>>{};
    for (final member in members) {
      grouped
          .putIfAbsent(member.read<String>('collection_id'), () => [])
          .add(_identity(member));
    }
    return [
      for (final row in rows)
        _collection(row, grouped[row.read<String>('id')] ?? const []),
    ];
  });

  Future<ManualVideoCollection> create({
    required String name,
    Iterable<MediaIdentity> items = const [],
    bool showOnHome = false,
  }) => _mutate(() async {
    final row = await database
        .customSelect('SELECT lower(hex(randomblob(16))) AS id')
        .getSingle();
    final id = row.read<String>('id');
    final now = _now;
    await database.customStatement(
      'INSERT INTO video_manual_collections VALUES (?,?,?,?,?)',
      [id, _name(name), showOnHome ? 1 : 0, now, now],
    );
    await _replaceItems(id, await _eligible(items));
    return _load(id);
  });

  Future<ManualVideoCollection> update(
    String id, {
    String? name,
    bool? showOnHome,
  }) => _mutate(() async {
    final current = await _load(id);
    await database.customStatement(
      '''
      UPDATE video_manual_collections SET name=?,show_on_home=?,updated_at=? WHERE id=?
    ''',
      [
        _name(name ?? current.name),
        (showOnHome ?? current.showOnHome) ? 1 : 0,
        _now,
        id,
      ],
    );
    return _load(id);
  });

  Future<void> delete(String id) => _mutate(
    () => database.customStatement(
      'DELETE FROM video_manual_collections WHERE id=?',
      [id],
    ),
  );

  Future<ManualVideoCollection> add(String id, Iterable<MediaIdentity> items) =>
      _editItems(
        id,
        (current) async =>
            {...current.itemIds, ...await _eligible(items)}.toList(),
      );

  Future<ManualVideoCollection> remove(
    String id,
    Iterable<MediaIdentity> items,
  ) => _editItems(id, (current) async {
    final removed = items.toSet();
    return current.itemIds.where((item) => !removed.contains(item)).toList();
  });

  Future<ManualVideoCollection> reorder(
    String id,
    Iterable<MediaIdentity> items,
    ManualVideoCollectionMove move,
  ) => _editItems(id, (current) async => current.reorderedItemIds(items, move));

  Future<void> ensureEntry(String collectionId, MediaIdentity identity) async {
    final row = await database
        .customSelect(
          '''
      SELECT 1 FROM video_manual_collection_items i
      JOIN media m USING(source_id,local_id) JOIN sources src ON src.id=m.source_id
      WHERE i.collection_id=? AND i.source_id=? AND i.local_id=? AND $manualCollectionMediaScope
    ''',
          variables: [
            Variable(collectionId),
            Variable(identity.sourceId),
            Variable(identity.localId),
          ],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('此视频已移除或不属于当前集合。');
  }

  Future<T> _mutate<T>(Future<T> Function() action) async {
    final value = await database.transaction(action);
    if (!_changes.isClosed) _changes.add(++_revision);
    return value;
  }

  Future<ManualVideoCollection> _editItems(
    String id,
    Future<List<MediaIdentity>> Function(ManualVideoCollection) edit,
  ) => _mutate(() async {
    final current = await _load(id);
    final updated = await edit(current);
    if (updated.length == current.itemIds.length &&
        updated.indexed.every(
          (entry) => current.itemIds[entry.$1] == entry.$2,
        )) {
      return current;
    }
    await _replaceItems(id, updated);
    await database.customStatement(
      'UPDATE video_manual_collections SET updated_at=? WHERE id=?',
      [_now, id],
    );
    return _load(id);
  });

  Future<ManualVideoCollection> _load(String id) async {
    final row = await database
        .customSelect(
          'SELECT * FROM video_manual_collections WHERE id=?',
          variables: [Variable(id)],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('此集合已删除。');
    final items = await database
        .customSelect(
          '''
      SELECT source_id,local_id FROM video_manual_collection_items WHERE collection_id=? ORDER BY position
    ''',
          variables: [Variable(id)],
        )
        .get();
    return _collection(row, items.map(_identity));
  }

  Future<List<MediaIdentity>> _eligible(Iterable<MediaIdentity> items) async {
    final requested = items.toSet();
    if (requested.isEmpty) return [];
    final rows = await database
        .customSelect(
          '''
      SELECT m.source_id,m.local_id FROM json_each(?) requested
      CROSS JOIN media m ON m.source_id=json_extract(requested.value,'\$[0]')
        AND m.local_id=json_extract(requested.value,'\$[1]')
      JOIN sources src ON src.id=m.source_id
      WHERE $manualCollectionMediaScope ORDER BY requested.key
    ''',
          variables: [Variable(_encode(requested))],
        )
        .get();
    if (rows.isEmpty) throw const SourceFailure('所选视频已移除或无法加入集合。');
    return rows.map(_identity).toList();
  }

  Future<void> _replaceItems(String id, List<MediaIdentity> items) async {
    await database.customStatement(
      'DELETE FROM video_manual_collection_items WHERE collection_id=?',
      [id],
    );
    if (items.isEmpty) return;
    await database.customStatement(
      '''
      INSERT INTO video_manual_collection_items(collection_id,source_id,local_id,position)
      SELECT ?,json_extract(value,'\$[0]'),json_extract(value,'\$[1]'),key FROM json_each(?)
    ''',
      [id, _encode(items)],
    );
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;
  static String _name(String name) => name.trim().isEmpty ? '新集合' : name.trim();
  static String _encode(Iterable<MediaIdentity> items) => jsonEncode([
    for (final item in items) [item.sourceId, item.localId],
  ]);
  static MediaIdentity _identity(QueryRow row) => (
    sourceId: row.read<String>('source_id'),
    localId: row.read<String>('local_id'),
  );
  static ManualVideoCollection _collection(
    QueryRow row,
    Iterable<MediaIdentity> items,
  ) => ManualVideoCollection(
    id: row.read<String>('id'),
    name: row.read<String>('name'),
    itemIds: List.unmodifiable(items),
    showOnHome: row.read<int>('show_on_home') != 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row.read<int>('created_at'),
      isUtc: true,
    ),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      row.read<int>('updated_at'),
      isUtc: true,
    ),
  );
}
