import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../domain/smart_video_collection.dart';

class SmartVideoCollectionRepository {
  SmartVideoCollectionRepository(this.database);
  final LibraryDatabase database;
  final _changes = StreamController<int>.broadcast();
  int _revision = 0;
  Stream<int> get changes => _changes.stream;
  Future<void> close() => _changes.close();

  Future<List<SmartVideoCollection>> list() async {
    final rows = await database
        .customSelect(
          'SELECT * FROM video_smart_collections ORDER BY updated_at DESC,name COLLATE NOCASE,id',
        )
        .get();
    return rows.map(_decode).toList();
  }

  Future<SmartVideoCollection> get(String id) async {
    final row = await database
        .customSelect(
          'SELECT * FROM video_smart_collections WHERE id=?',
          variables: [Variable(id)],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('此智能集合已删除。');
    return _decode(row);
  }

  Future<SmartVideoCollection> create({
    required String name,
    SmartVideoCollectionMediaScope mediaScope =
        SmartVideoCollectionMediaScope.all,
    SmartVideoCollectionStateFilter stateFilter =
        SmartVideoCollectionStateFilter.any,
    SmartVideoCollectionRecency recency = SmartVideoCollectionRecency.anytime,
    SmartVideoCollectionRules rules = const SmartVideoCollectionRules(),
    bool showOnHome = false,
  }) => _mutate(() async {
    final row = await database
        .customSelect('SELECT lower(hex(randomblob(16))) AS id')
        .getSingle();
    final value = SmartVideoCollection(
      id: row.read<String>('id'),
      name: name,
      mediaScope: mediaScope,
      stateFilter: stateFilter,
      recency: recency,
      rules: rules,
      showOnHome: showOnHome,
    );
    await _write(value);
    return get(value.id);
  });

  Future<SmartVideoCollection> update(
    String id, {
    String? name,
    SmartVideoCollectionMediaScope? mediaScope,
    SmartVideoCollectionStateFilter? stateFilter,
    SmartVideoCollectionRecency? recency,
    SmartVideoCollectionRules? rules,
    bool? showOnHome,
  }) => _mutate(() async {
    final current = await get(id);
    await _write(
      current.copyWith(
        name: name,
        mediaScope: mediaScope,
        stateFilter: stateFilter,
        recency: recency,
        rules: rules,
        showOnHome: showOnHome,
      ),
    );
    return get(id);
  });

  Future<void> delete(String id) => _mutate(
    () => database.customStatement(
      'DELETE FROM video_smart_collections WHERE id=?',
      [id],
    ),
  );

  Future<T> _mutate<T>(Future<T> Function() action) async {
    final value = await database.transaction(action);
    if (!_changes.isClosed) _changes.add(++_revision);
    return value;
  }

  Future<void> _write(SmartVideoCollection collection) =>
      database.customStatement(
        '''
    INSERT INTO video_smart_collections(id,name,media_scope,state_filter,recency_days,rules_json,show_on_home,created_at,updated_at)
    VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(id) DO UPDATE SET name=excluded.name,media_scope=excluded.media_scope,state_filter=excluded.state_filter,
      recency_days=excluded.recency_days,rules_json=excluded.rules_json,show_on_home=excluded.show_on_home,updated_at=excluded.updated_at
  ''',
        [
          collection.id,
          collection.name.trim().isEmpty ? '智能集合' : collection.name.trim(),
          collection.mediaScope.name,
          collection.stateFilter.name,
          collection.recency.days,
          jsonEncode(collection.rules.toJson()),
          collection.showOnHome ? 1 : 0,
          collection.createdAt.millisecondsSinceEpoch,
          DateTime.now().millisecondsSinceEpoch,
        ],
      );

  SmartVideoCollection _decode(QueryRow row) => SmartVideoCollection(
    id: row.read<String>('id'),
    name: row.read<String>('name'),
    mediaScope:
        SmartVideoCollectionMediaScope.values
            .where((v) => v.name == row.read<String>('media_scope'))
            .firstOrNull ??
        SmartVideoCollectionMediaScope.all,
    stateFilter:
        SmartVideoCollectionStateFilter.values
            .where((v) => v.name == row.read<String>('state_filter'))
            .firstOrNull ??
        SmartVideoCollectionStateFilter.any,
    recency:
        SmartVideoCollectionRecency.values
            .where((v) => v.days == row.read<int>('recency_days'))
            .firstOrNull ??
        SmartVideoCollectionRecency.anytime,
    rules: _rules(row.read<String>('rules_json')),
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

  SmartVideoCollectionRules _rules(String text) {
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic>
          ? SmartVideoCollectionRules.fromJson(value)
          : const SmartVideoCollectionRules();
    } on FormatException {
      return const SmartVideoCollectionRules();
    }
  }
}
