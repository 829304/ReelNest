import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/scroll_hover_scope.dart';
import '../../../ui/widgets/video_library_page_header.dart';
import '../application/music_playlists.dart';
import '../application/music_providers.dart';
import '../domain/music_library.dart';
import '../domain/music_m3u.dart';
import '../domain/music_playlist.dart';
import 'music_artwork.dart';

Future<void> editMusicPlaylist(
  BuildContext context, {
  MusicPlaylist? playlist,
  bool smart = false,
  List<MusicTrack> tracks = const [],
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _PlaylistEditor(playlist: playlist, smart: smart, tracks: tracks),
);

Future<void> addToMusicPlaylist(
  BuildContext context,
  List<MusicTrack> tracks,
) => showDialog<void>(
  context: context,
  builder: (dialog) => Consumer(
    builder: (context, ref, _) => AlertDialog(
      title: const Text('添加到歌单'),
      content: SizedBox(
        width: 360,
        child: ref
            .watch(musicPlaylistsProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => const Text('歌单读取失败。'),
              data: (playlists) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final playlist in playlists.where(
                    (item) => item.rule == null,
                  ))
                    ListTile(
                      title: Text(playlist.name),
                      onTap: () async {
                        try {
                          await ref
                              .read(musicPlaylistsProvider.notifier)
                              .add(
                                playlist.id,
                                tracks.map((item) => item.identity),
                              );
                          if (dialog.mounted) Navigator.pop(dialog);
                        } catch (_) {
                          if (dialog.mounted) {
                            showAppToast(
                              dialog,
                              '添加到歌单失败。',
                              kind: AppFeedbackKind.error,
                            );
                          }
                        }
                      },
                    ),
                ],
              ),
            ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(dialog);
            editMusicPlaylist(context, tracks: tracks);
          },
          child: const Text('新建歌单'),
        ),
      ],
    ),
  ),
);

class _PlaylistEditor extends ConsumerStatefulWidget {
  const _PlaylistEditor({
    required this.playlist,
    required this.smart,
    required this.tracks,
  });
  final MusicPlaylist? playlist;
  final bool smart;
  final List<MusicTrack> tracks;

  @override
  ConsumerState<_PlaylistEditor> createState() => _PlaylistEditorState();
}

class _PlaylistEditorState extends ConsumerState<_PlaylistEditor> {
  late final _name = TextEditingController(text: widget.playlist?.name ?? '');
  late var _rule = widget.playlist?.rule ?? defaultMusicPlaylistRule;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(musicPlaylistsProvider.notifier)
          .save(
            _name.text,
            id: widget.playlist?.id,
            rule: widget.smart ? _rule : null,
            items: widget.tracks.map((track) => track.identity).toList(),
          );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is SourceFailure ? error.message : '歌单保存失败，请重试。';
        });
      }
    }
  }

  Widget _field<T>(
    String label,
    T value,
    List<T> values,
    String Function(T) describe,
    ValueChanged<T> select,
  ) => DropdownButtonFormField<T>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in values)
        DropdownMenuItem(value: item, child: Text(describe(item))),
    ],
    onChanged: _saving
        ? null
        : (item) {
            if (item != null) select(item);
          },
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.playlist != null
          ? (widget.smart ? '编辑智能歌单' : '重命名歌单')
          : (widget.smart ? '新建智能歌单' : '新建歌单'),
    ),
    content: SizedBox(
      width: 390,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              enabled: !_saving,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(labelText: '歌单名称', errorText: _error),
            ),
            if (widget.smart) ...[
              _field(
                '筛选',
                _rule.filter,
                MusicPlaylistFilter.values,
                (v) => v.label,
                (v) => _rule = (
                  filter: v,
                  days: _rule.days,
                  sort: _rule.sort,
                  limit: _rule.limit,
                ),
              ),
              _field(
                '加入时间',
                _rule.days,
                [0, 7, 30, 90],
                (v) => v == 0 ? '不限' : '最近 $v 天',
                (v) => _rule = (
                  filter: _rule.filter,
                  days: v,
                  sort: _rule.sort,
                  limit: _rule.limit,
                ),
              ),
              _field(
                '排序',
                _rule.sort,
                MusicPlaylistSort.values,
                (v) => v.label,
                (v) => _rule = (
                  filter: _rule.filter,
                  days: _rule.days,
                  sort: v,
                  limit: _rule.limit,
                ),
              ),
              _field(
                '数量',
                _rule.limit,
                [0, 25, 50, 100, 200],
                (v) => v == 0 ? '不限' : '前 $v 首',
                (v) => _rule = (
                  filter: _rule.filter,
                  days: _rule.days,
                  sort: _rule.sort,
                  limit: v,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? '正在保存' : '保存'),
      ),
    ],
  );
}

class MusicPlaylistsPage extends ConsumerStatefulWidget {
  const MusicPlaylistsPage({super.key});

  @override
  ConsumerState<MusicPlaylistsPage> createState() => _MusicPlaylistsPageState();
}

class _MusicPlaylistsPageState extends ConsumerState<MusicPlaylistsPage> {
  String? _selected;
  static const _m3uTypes = [
    XTypeGroup(label: 'M3U 歌单', extensions: ['m3u', 'm3u8']),
  ];

  Future<void> _importM3u() => _perform(() async {
    final file = await openFile(acceptedTypeGroups: _m3uTypes);
    if (file == null || !mounted) return;
    final handle = await File(file.path).open();
    late final List<int> bytes;
    try {
      bytes = await handle.read(2 * 1024 * 1024 + 1);
    } finally {
      await handle.close();
    }
    if (bytes.length > 2 * 1024 * 1024) {
      throw const SourceFailure('M3U 文件超过 2 MB。');
    }
    if (!mounted) return;
    final paths = await ref.read(musicRepositoryProvider).localTrackPaths();
    final ids = matchMusicM3u(utf8.decode(bytes), p.dirname(file.path), paths);
    if (ids.isEmpty) throw const SourceFailure('M3U 中没有匹配的库内歌曲。');
    if (!mounted) return;
    await ref
        .read(musicPlaylistsProvider.notifier)
        .save(p.basenameWithoutExtension(file.path), items: ids);
    if (mounted) showAppToast(context, '已导入 ${ids.length} 首歌曲');
  });

  Future<void> _exportM3u(MusicPlaylist playlist, List<MusicTrack> entries) =>
      _perform(() async {
        final paths = await ref.read(musicRepositoryProvider).localTrackPaths();
        if (!entries.any((track) => paths.containsKey(track.identity))) {
          throw const SourceFailure('没有可导出的本地歌曲。');
        }
        if (!mounted) return;
        final name = playlist.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
        final destination = await getSaveLocation(
          suggestedName: '$name.m3u8',
          acceptedTypeGroups: _m3uTypes,
        );
        if (destination == null) return;
        if (!const {
          '.m3u',
          '.m3u8',
        }.contains(p.extension(destination.path).toLowerCase())) {
          throw const SourceFailure('请选择 .m3u 或 .m3u8 文件。');
        }
        await File(destination.path)
            .writeAsString(exportMusicM3u(entries, paths));
        if (mounted) showAppToast(context, '歌单已导出');
      });

  Future<void> _perform(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          error is SourceFailure ? error.message : '无法更新歌单，请重试。',
          kind: AppFeedbackKind.error,
        );
      }
    }
  }

  Future<void> _delete(MusicPlaylist playlist) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${playlist.name}」？'),
        content: const Text('歌曲仍会保留在音乐库中。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除歌单'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    await _perform(
      () => ref.read(musicPlaylistsProvider.notifier).delete(playlist.id),
    );
    if (mounted && _selected == playlist.id) setState(() => _selected = null);
  }

  Future<void> _playPlaylist(MusicPlaylist playlist) => _perform(() async {
    final provider = musicPlaylistTracksProvider(playlist);
    final subscription = ref.listenManual(provider, (_, _) {});
    try {
      final tracks = await ref.read(provider.future);
      if (!mounted) return;
      if (tracks.isEmpty) throw const SourceFailure('该歌单暂无可播放歌曲。');
      await ref
          .read(musicPlaybackProvider.notifier)
          .play(tracks.first, queue: tracks);
    } finally {
      subscription.close();
    }
  });

  @override
  Widget build(BuildContext context) {
    final playlists = ref.watch(musicPlaylistsProvider);
    final selected = playlists.value
        ?.where((item) => item.id == _selected)
        .firstOrNull;
    final tracks = selected == null
        ? null
        : ref.watch(musicPlaylistTracksProvider(selected));
    final entries = tracks?.value ?? const <MusicTrack>[];
    return ScrollHoverScope(
      child: CustomScrollView(
        key: PageStorageKey(('music-playlists', selected?.id)),
        primary: false,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            sliver: SliverToBoxAdapter(
              child: VideoLibraryPageHeader(
                title: selected?.name ?? '歌单',
                subtitle: selected == null
                    ? '管理手动歌单与智能歌单'
                    : '${entries.length} 首歌曲',
                leading: const Icon(Icons.queue_music_rounded, size: 48),
                actions: Wrap(
                  spacing: 8,
                  children: [
                    if (selected == null) ...[
                      OutlinedButton(
                        onPressed: _importM3u,
                        child: const Text('导入 M3U'),
                      ),
                      OutlinedButton(
                        onPressed: () =>
                            editMusicPlaylist(context, smart: true),
                        child: const Text('新建智能歌单'),
                      ),
                      FilledButton(
                        onPressed: () => editMusicPlaylist(context),
                        child: const Text('新建歌单'),
                      ),
                    ] else ...[
                      OutlinedButton(
                        onPressed: () => setState(() => _selected = null),
                        child: const Text('返回'),
                      ),
                      OutlinedButton(
                        onPressed: () => editMusicPlaylist(
                          context,
                          playlist: selected,
                          smart: selected.rule != null,
                        ),
                        child: const Text('编辑'),
                      ),
                      OutlinedButton(
                        onPressed: () => _delete(selected),
                        child: const Text('删除'),
                      ),
                      if (selected.rule == null)
                        OutlinedButton(
                          onPressed: entries.any((track) => !track.remote)
                              ? () => _exportM3u(selected, entries)
                              : null,
                          child: const Text('导出 M3U'),
                        ),
                      FilledButton(
                        onPressed: entries.isEmpty
                            ? null
                            : () => _play(entries.first, entries),
                        child: const Text('播放全部'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (playlists.hasError || tracks?.hasError == true)
            const SliverToBoxAdapter(child: Center(child: Text('无法读取歌单，请重试。')))
          else if (playlists.isLoading || tracks?.isLoading == true)
            const SliverToBoxAdapter(child: LinearProgressIndicator())
          else if (selected == null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 110),
              sliver: SliverList.builder(
                itemCount: playlists.value?.length ?? 0,
                itemBuilder: (context, i) {
                  final playlist = playlists.value![i];
                  return _PlaylistCard(
                    key: ValueKey(playlist.id),
                    playlist: playlist,
                    onOpen: () => setState(() => _selected = playlist.id),
                    onPlay: () => _playPlaylist(playlist),
                    onEdit: () => editMusicPlaylist(
                      context,
                      playlist: playlist,
                      smart: playlist.rule != null,
                    ),
                    onDelete: () => _delete(playlist),
                  );
                },
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 110),
              sliver: SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final track = entries[i];
                  final writer = ref.read(musicPlaylistsProvider.notifier);
                  return ListTile(
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${track.displayArtist} · ${track.displayAlbum}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    leading: SizedBox.square(
                      dimension: 36,
                      child: MusicTrackArtwork(track: track, borderRadius: 8),
                    ),
                    onTap: () => _play(track, entries),
                    trailing: selected.rule == null
                        ? PopupMenuButton<String>(
                            tooltip: '曲目操作',
                            onSelected: (value) => _perform(
                              () => switch (value) {
                                'up' => writer.move(
                                  selected.id,
                                  track.identity,
                                  entries[i - 1].identity,
                                ),
                                'down' => writer.move(
                                  selected.id,
                                  entries[i + 1].identity,
                                  track.identity,
                                ),
                                _ => writer.remove(selected.id, track.identity),
                              },
                            ),
                            itemBuilder: (_) => [
                              if (i > 0)
                                const PopupMenuItem(
                                  value: 'up',
                                  child: Text('上移'),
                                ),
                              if (i + 1 < entries.length)
                                const PopupMenuItem(
                                  value: 'down',
                                  child: Text('下移'),
                                ),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('移出歌单'),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
          if (playlists.hasValue &&
              selected == null &&
              playlists.value!.isEmpty)
            const SliverToBoxAdapter(child: Center(child: Text('还没有歌单'))),
          if (tracks?.hasValue == true && entries.isEmpty)
            const SliverToBoxAdapter(child: Center(child: Text('还没有歌曲'))),
        ],
      ),
    );
  }

  void _play(MusicTrack track, List<MusicTrack> queue) =>
      ref.read(musicPlaybackProvider.notifier).play(track, queue: queue);
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.onOpen,
    required this.onPlay,
    required this.onEdit,
    required this.onDelete,
    super.key,
  });
  final MusicPlaylist playlist;
  final VoidCallback onOpen, onPlay, onEdit, onDelete;

  @override
  Widget build(BuildContext context) {
    final smart = playlist.rule;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(smart == null ? Icons.queue_music : Icons.auto_awesome),
        ),
        title: Text(
          playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          smart == null
              ? '${playlist.items.length} 首'
              : '${smart.filter.label} · 按${smart.sort.label}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: onOpen,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '播放 ${playlist.name}',
              icon: const Icon(Icons.play_arrow_rounded),
              onPressed: smart == null && playlist.items.isEmpty
                  ? null
                  : onPlay,
            ),
            PopupMenuButton<String>(
              tooltip: '歌单管理',
              onSelected: (value) => value == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(smart == null ? '重命名' : '编辑规则'),
                ),
                const PopupMenuItem(value: 'delete', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
