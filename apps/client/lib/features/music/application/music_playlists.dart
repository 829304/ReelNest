import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/data/emby_connection_repository.dart'
    show newEmbyIdentity;
import '../domain/music_playlist.dart';
import '../domain/music_library.dart';
import 'music_providers.dart';

final musicPlaylistsProvider =
    AsyncNotifierProvider<MusicPlaylists, List<MusicPlaylist>>(
      MusicPlaylists.new,
    );

class MusicPlaylists extends AsyncNotifier<List<MusicPlaylist>> {
  static const _prefix = 'music.playlist.';

  LibraryDatabase get _database => ref.read(musicRepositoryProvider).database;

  @override
  Future<List<MusicPlaylist>> build() async {
    final db = ref.watch(musicRepositoryProvider).database;
    return _read(db);
  }

  Future<List<MusicPlaylist>> _read(LibraryDatabase db) async {
    final rows = await db
        .customSelect(
          'SELECT key,value FROM player_preferences WHERE key LIKE ?',
          variables: [const Variable('music.playlist.%')],
        )
        .get();
    return [
      for (final row in rows)
        _decode(
          row.read<String>('key').substring(_prefix.length),
          row.read<String>('value'),
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> save(
    String name, {
    String? id,
    MusicPlaylistRule? rule,
    List<MediaIdentity> items = const [],
  }) => _write((db) async {
    final label = name.trim();
    if (label.isEmpty) throw const SourceFailure('请输入歌单名称。');
    final key = '$_prefix${id ?? newEmbyIdentity()}';
    final previous = id == null ? null : await db.preferenceValue(key);
    if (id != null && previous == null) {
      throw const SourceFailure('该歌单已删除。');
    }
    await db.writePreference(
      key,
      _encode(
        MusicPlaylist(
          id: id ?? '',
          name: label,
          rule: rule,
          items: previous == null
              ? items.toSet().toList()
              : _decode(id!, previous).items,
        ),
      ),
    );
  });

  Future<void> add(String id, Iterable<MediaIdentity> items) =>
      _changeItems(id, (current) => {...current, ...items}.toList());

  Future<void> remove(String id, MediaIdentity item) =>
      _changeItems(id, (current) => current.where((id) => id != item).toList());

  Future<void> move(String id, MediaIdentity item, MediaIdentity before) =>
      _changeItems(id, (current) {
        if (item == before || !current.remove(item)) return current;
        final index = current.indexOf(before);
        current.insert(index < 0 ? current.length : index, item);
        return current;
      });

  Future<void> delete(String id) => _write(
    (db) => db.customStatement('DELETE FROM player_preferences WHERE key=?', [
      '$_prefix$id',
    ]),
  );

  Future<void> _changeItems(
    String id,
    List<MediaIdentity> Function(List<MediaIdentity>) change,
  ) => _write((db) async {
    final key = '$_prefix$id';
    final value = await db.preferenceValue(key);
    if (value == null) throw const SourceFailure('该歌单已删除。');
    final playlist = _decode(id, value);
    if (playlist.rule != null) throw const SourceFailure('智能歌单由规则生成。');
    await db.writePreference(
      key,
      _encode(
        MusicPlaylist(
          id: id,
          name: playlist.name,
          items: change(playlist.items.toList()),
        ),
      ),
    );
  });

  Future<void> _write(Future<void> Function(LibraryDatabase) action) async {
    final db = _database;
    await db.transaction(() => action(db));
    if (ref.mounted) ref.invalidateSelf();
  }

  String _encode(MusicPlaylist playlist) => jsonEncode({
    'name': playlist.name,
    'items': [
      for (final id in playlist.items) [id.sourceId, id.localId],
    ],
    if (playlist.rule case final rule?)
      'rule': {
        'filter': rule.filter.name,
        'days': rule.days,
        'sort': rule.sort.name,
        'limit': rule.limit,
      },
  });

  MusicPlaylist _decode(String id, String value) {
    final json = jsonDecode(value) as Map<String, dynamic>;
    final rule = json['rule'] as Map<String, dynamic>?;
    return MusicPlaylist(
      id: id,
      name: json['name'] as String,
      items: [
        for (final pair in (json['items'] as List).cast<List>())
          (sourceId: pair[0] as String, localId: pair[1] as String),
      ],
      rule: rule == null
          ? null
          : (
              filter: MusicPlaylistFilter.values.byName(
                rule['filter'] as String,
              ),
              days: rule['days'] as int,
              sort: MusicPlaylistSort.values.byName(rule['sort'] as String),
              limit: rule['limit'] as int,
            ),
    );
  }
}

final musicPlaylistTracksProvider = FutureProvider.autoDispose
    .family<List<MusicTrack>, MusicPlaylist>((ref, playlist) async {
      final repo = ref.watch(musicRepositoryProvider);
      if (playlist.rule == null) {
        final source = ref.watch(sourceRepositoryProvider);
        ref.watch(sourceChangesProvider.select((_) => source.contentRevision));
        ref.watch(musicLibraryProvider);
        // Include source-scoped remote tracks selected from their library pages.
        return repo.restoreQueue(playlist.items);
      }
      final snapshot = await ref.watch(musicLibraryProvider.future);
      return playlist.resolve(snapshot.tracks);
    });
