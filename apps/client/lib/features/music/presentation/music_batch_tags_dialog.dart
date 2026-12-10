import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/music_batch_tags.dart';
import '../application/music_providers.dart';
import '../domain/music_library.dart';
import '../domain/music_lookup.dart';
import 'music_artwork.dart';

class MusicBatchTagsSettings extends ConsumerWidget {
  const MusicBatchTagsSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(
      musicLibraryProvider.select(
        (library) => library.value?.tracks.isNotEmpty,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        const AppSettingsSubsectionHeader(title: '音乐', icon: Icons.music_note),
        AppSettingsRow(
          title: '音乐增量补充',
          icon: Icons.auto_awesome_outlined,
          trailing: SourceSheetButton(
            label: '补充缺失信息',
            prominent: true,
            onPressed: library == true
                ? () => showMusicBatchTagsDialog(context, autoStart: true)
                : null,
          ),
        ),
        const AppSettingsDescription(
          text: '点击后会将未匹配歌曲的曲名、艺术家和专辑发送给 MusicBrainz 和 LRCLIB，查询资料与歌词。匹配结果可预览，确认后应用。',
        ),
        AppSettingsRow(
          title: '音乐元数据获取',
          subtitle: '预览、编辑、写回',
          icon: Icons.sell_outlined,
          trailing: SourceSheetButton(
            label: '打开控制台…',
            icon: const Icon(Icons.sell_outlined),
            prominent: true,
            onPressed: library == true
                ? () => showMusicBatchTagsDialog(context)
                : null,
          ),
        ),
      ],
    );
  }
}

Future<void> showMusicBatchTagsDialog(
  BuildContext context, {
  bool autoStart = false,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _MusicBatchTagsDialog(autoStart: autoStart),
);

enum _Work { matching, applying }

enum _Status {
  matched('已匹配', Icons.auto_awesome_outlined),
  noMatch('未找到', Icons.search),
  updated('已更新库', Icons.check_circle_outline),
  written('已写入文件', Icons.verified_outlined),
  failed('失败', Icons.warning_amber_rounded);

  const _Status(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _scopes = {
  MusicBatchScope.unmatched: ('未匹配', Icons.help_outline),
  MusicBatchScope.all: ('全部音乐', Icons.library_music_outlined),
  MusicBatchScope.missingArtwork: ('缺少封面', Icons.image_outlined),
  MusicBatchScope.favorites: ('收藏', Icons.favorite_border),
};

const _fields = {
  'title': '歌曲名',
  'artist': '艺术家',
  'album': '专辑',
  'trackNumber': '曲序',
  'year': '年份',
  'genre': '流派 / 标签',
  'lyrics': '歌词标签',
};

class _Candidate {
  _Candidate(this.track, MusicBatchDraft? draft, {String? failure})
    : artworkPath = draft?.artworkPath,
      artworkReference = draft?.artworkReference,
      selected = draft != null,
      status = draft != null
          ? _Status.matched
          : failure != null
          ? _Status.failed
          : _Status.noMatch,
      message = failure ?? (draft?.warnings.join(' ') ?? '可展开后手动编辑标签。'),
      tags = draft == null
          ? {
              'title': track.title,
              'artist': track.artist,
              'album': track.album,
              'genre': track.genre,
              'year': track.year,
              'trackNumber': track.trackNumber,
            }
          : Map.of(draft.tags) {
    tags.putIfAbsent('title', () => track.title);
  }

  final MusicTrack track;
  final Map<String, Object?> tags;
  final String? artworkPath, artworkReference;
  bool selected, expanded = false, includeArtwork = true;
  _Status status;
  String message;

  bool get applied => status == _Status.updated || status == _Status.written;
  String value(String key) => tags[key]?.toString() ?? '';
}

class _MusicBatchTagsDialog extends ConsumerStatefulWidget {
  const _MusicBatchTagsDialog({required this.autoStart});
  final bool autoStart;

  @override
  ConsumerState<_MusicBatchTagsDialog> createState() =>
      _MusicBatchTagsDialogState();
}

class _MusicBatchTagsDialogState extends ConsumerState<_MusicBatchTagsDialog> {
  MusicBatchScope _scope = MusicBatchScope.unmatched;
  MusicLookupProvider _provider = MusicLookupProvider.musicBrainz;
  late bool _lyrics = widget.autoStart;
  bool _write = false, _loading = true;
  List<MusicTrack> _tracks = const [], _filtered = const [];
  final _rows = <_Candidate>[];
  String _filter = '', _progress = '准备匹配音乐元数据';
  String? _loadError;
  int _loadRevision = 0, _processed = 0, _total = 0;
  _Work? _work;
  ScanCancellation? _cancel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(autoStart: widget.autoStart));
    });
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  List<MusicTrack> _filterTracks() {
    final query = _filter.trim().toLowerCase();
    return query.isEmpty
        ? _tracks
        : _tracks
              .where((track) {
                return [
                  track.title,
                  track.artist,
                  track.album,
                ].nonNulls.any((value) => value.toLowerCase().contains(query));
              })
              .toList(growable: false);
  }

  Future<void> _load({bool autoStart = false}) async {
    final revision = ++_loadRevision;
    setState(() {
      _loading = true;
      _loadError = null;
      _rows.clear();
      _tracks = _filtered = const [];
      _progress = '准备匹配音乐元数据';
    });
    try {
      final tracks = await ref.read(musicBatchTagsProvider).tracks(_scope);
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _tracks = tracks;
        _filtered = _filterTracks();
        _loading = false;
      });
      if (autoStart) await _match();
    } catch (error) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loadError = _error(error, '读取音乐库失败，请重试。');
        _loading = false;
      });
    }
  }

  String _error(Object error, String fallback) =>
      error is SourceFailure ? error.message : fallback;

  ScanCancellation _start(_Work work, int total) {
    final cancel = ScanCancellation();
    setState(() {
      _cancel = cancel;
      _work = work;
      _processed = 0;
      _total = total;
      _progress = work == _Work.matching ? '正在匹配…' : '正在应用…';
    });
    return cancel;
  }

  void _finish(String message) {
    if (!mounted) return;
    setState(() {
      _cancel = null;
      _work = null;
      _progress = message;
    });
  }

  Future<void> _match() async {
    if (_work != null || _loading || _filtered.isEmpty) return;
    final service = ref.read(musicBatchTagsProvider);
    final tracks = _filtered;
    final provider = _provider;
    final includeLyrics = _lyrics;
    _rows.clear();
    final token = _start(_Work.matching, tracks.length);
    var matched = 0;
    for (final track in tracks) {
      if (!mounted || token.isCancelled) break;
      _Candidate row;
      try {
        final draft = await service.match(
          track,
          provider: provider,
          includeLyrics: includeLyrics,
          cancellation: token,
        );
        if (draft != null) matched++;
        row = _Candidate(track, draft);
      } on ScanCancelled {
        break;
      } catch (error) {
        row = _Candidate(track, null, failure: _error(error, '在线匹配失败。'));
      }
      if (!mounted || token.isCancelled) break;
      setState(() {
        _rows.add(row);
        _processed++;
        _progress = '$_processed/$_total  ${track.title}';
      });
    }
    _finish(
      token.isCancelled
          ? '匹配已停止，保留 ${_rows.length} 条结果。'
          : '完成 $matched/${tracks.length} 首匹配。',
    );
  }

  Map<String, Object?> _validatedTags(_Candidate row) {
    final tags = Map<String, Object?>.of(row.tags);
    if (row.value('title').trim().isEmpty) throw const SourceFailure('请输入歌曲名。');
    for (final key in _fields.keys) {
      final value = row.value(key).trim();
      if (value.isEmpty) {
        tags.remove(key);
      } else if (key == 'year' || key == 'trackNumber') {
        final number = int.tryParse(value);
        if (number == null || number <= 0) {
          throw const SourceFailure('年份和曲序须为正整数。');
        }
        tags[key] = number;
      } else {
        tags[key] = value;
      }
    }
    return tags;
  }

  Future<void> _apply() async {
    if (_work != null) return;
    final selected = _rows.where((row) => row.selected).toList(growable: false);
    if (selected.isEmpty) return;
    final write = _write;
    final service = ref.read(musicBatchTagsProvider);
    final token = _start(_Work.applying, selected.length);
    var completed = 0;
    for (final row in selected) {
      if (!mounted || token.isCancelled) break;
      try {
        final result = await service.apply(
          row.track,
          _validatedTags(row),
          artworkReference: row.includeArtwork ? row.artworkReference : null,
          writeFileTags: write,
          cancellation: token,
        );
        row
          ..status = result.didWriteFile ? _Status.written : _Status.updated
          ..message = result.warning ?? ''
          ..selected = false;
        completed++;
      } on ScanCancelled {
        break;
      } catch (error) {
        row
          ..status = _Status.failed
          ..message = _error(error, '此曲目保存失败，请重试。');
      }
      if (!mounted) break;
      setState(() {
        _processed++;
        _progress = '$_processed/$_total  ${row.track.title}';
      });
    }
    _finish(
      token.isCancelled
          ? '应用已停止，已更新 $completed/${selected.length} 首。'
          : '完成 $completed/${selected.length} 首更新。',
    );
  }

  void _stop() => setState(() => _cancel?.cancel());

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final selected = _rows.where((row) => row.selected).length;
    final idle = _work == null;
    return PopScope(
      canPop: _work != _Work.applying,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _cancel?.cancel();
      },
      child: Dialog(
        backgroundColor: palette.page,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 1040,
          height: 800,
          child: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  key: const ValueKey('music-batch-scroll'),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            _header(palette, selected),
                            _controls(palette, idle),
                          ],
                        ),
                      ),
                    ),
                    if (_rows.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                          child: _empty(palette),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                        sliver: SliverList.builder(
                          itemCount: _rows.length,
                          itemBuilder: (context, index) {
                            final row = _rows[index];
                            return Padding(
                              key: ObjectKey(row),
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _candidate(row, palette, idle),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              _footer(palette, selected),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(SourceSheetPalette palette, int selected) => Row(
    children: [
      Icon(Icons.sell_outlined, color: palette.selectedTint),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('音乐元数据获取', style: Theme.of(context).textTheme.titleLarge),
            Text(
              _loading
                  ? '正在读取音乐库…'
                  : '${_filtered.length} 首可处理 · 已选 $selected 首',
              style: TextStyle(color: palette.secondary),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: '关闭',
        icon: const Icon(Icons.close),
        onPressed: _work == _Work.applying
            ? null
            : () => Navigator.pop(context),
      ),
    ],
  );

  Widget _surface(
    SourceSheetPalette palette,
    Widget child, {
    bool selected = false,
  }) => Container(
    decoration: BoxDecoration(
      color: selected ? palette.iconChip : palette.card,
      border: Border.all(color: palette.border),
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.all(12),
    child: child,
  );

  Widget _controls(SourceSheetPalette palette, bool idle) => _surface(
    palette,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: scope, value: (label, icon))
                in _scopes.entries)
              FilterChip(
                label: Text(label),
                avatar: Icon(icon, size: 16),
                selected: _scope == scope,
                onSelected: !idle
                    ? null
                    : (selected) {
                        if (!selected) return;
                        _scope = scope;
                        unawaited(_load());
                      },
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: TextField(
                key: const ValueKey('music-batch-filter'),
                enabled: idle,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  labelText: '过滤歌曲',
                  isDense: true,
                ),
                onChanged: (value) => setState(() {
                  _filter = value;
                  _filtered = _filterTracks();
                }),
              ),
            ),
            AppMenuControl<MusicLookupProvider>(
              key: const ValueKey('music-batch-provider'),
              value: _provider,
              label: _provider.label,
              tooltip: '选择音乐资料来源',
              enabled: idle,
              values: const [
                MusicLookupProvider.musicBrainz,
                MusicLookupProvider.iTunes,
              ],
              itemLabel: (provider) => provider.label,
              onSelected: (value) => setState(() => _provider = value),
            ),
            FilterChip(
              key: const ValueKey('music-batch-lyrics'),
              label: const Text('歌词'),
              avatar: const Icon(Icons.lyrics_outlined, size: 16),
              selected: _lyrics,
              onSelected: idle
                  ? (value) => setState(() => _lyrics = value)
                  : null,
            ),
            FilterChip(
              key: const ValueKey('music-batch-write'),
              label: const Text('写入文件'),
              avatar: const Icon(Icons.edit_note, size: 16),
              selected: _write,
              onSelected: idle
                  ? (value) => setState(() => _write = value)
                  : null,
            ),
          ],
        ),
        Text(
          '开始匹配会将范围内歌曲的曲名、艺术家和专辑发送给 ${_provider.label}${_lyrics ? ' 和 LRCLIB' : ''}。',
          style: TextStyle(color: palette.secondary, fontSize: 12),
        ),
        Divider(height: 1, color: palette.border),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.end,
          children: [
            SourceSheetButton(
              label: '全选',
              onPressed: idle && _rows.isNotEmpty
                  ? () => _selectAll(true)
                  : null,
            ),
            SourceSheetButton(
              label: '清空',
              onPressed: idle && _rows.isNotEmpty
                  ? () => _selectAll(false)
                  : null,
            ),
            SourceSheetButton(
              key: const ValueKey('music-batch-match'),
              label: _work == _Work.matching ? '匹配中' : '开始匹配',
              icon: const Icon(Icons.auto_awesome_outlined),
              prominent: true,
              onPressed:
                  idle &&
                      !_loading &&
                      _loadError == null &&
                      _filtered.isNotEmpty
                  ? _match
                  : null,
            ),
          ],
        ),
      ],
    ),
  );

  void _selectAll(bool selected) => setState(() {
    for (final row in _rows) {
      row.selected = selected && !row.applied;
    }
  });

  Widget _empty(SourceSheetPalette palette) => _surface(
    palette,
    Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Icon(Icons.sell_outlined, color: palette.selectedTint, size: 32),
            Text(
              _loadError ??
                  (_loading
                      ? '正在读取音乐库…'
                      : _filtered.isEmpty
                      ? '没有可处理的歌曲'
                      : '选择范围后开始匹配'),
            ),
            if (_loadError != null)
              SourceSheetButton(label: '重试', onPressed: _load),
          ],
        ),
      ),
    ),
  );

  Widget _footer(SourceSheetPalette palette, int selected) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
    decoration: BoxDecoration(
      color: palette.page,
      border: Border(top: BorderSide(color: palette.border)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        if (_work != null) LinearProgressIndicator(value: _processed / _total),
        Semantics(
          liveRegion: true,
          child: Text(
            _cancel?.isCancelled == true ? '正在停止…' : _progress,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          _write ? '写入会修改来源中受支持的音频文件。每首会显示写入结果。' : '默认只更新 ReelNest 媒体库索引。',
          style: TextStyle(color: palette.secondary, fontSize: 12),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (_work != null)
              SourceSheetButton(
                label: '停止',
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: _cancel?.isCancelled == true ? null : _stop,
              ),
            SourceSheetButton(
              key: const ValueKey('music-batch-apply'),
              label: _write ? '写入所选' : '更新所选',
              icon: Icon(
                _write ? Icons.save_outlined : Icons.check_circle_outline,
              ),
              prominent: true,
              onPressed: _work == null && selected > 0 ? _apply : null,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _candidate(_Candidate row, SourceSheetPalette palette, bool idle) {
    final title = row.value('title');
    final detail = [
      row.tags['artist'] ?? row.track.displayArtist,
      row.tags['album'] ?? row.track.displayAlbum,
      row.tags['year'] ?? row.track.year,
    ].nonNulls.join(' · ');
    final color = switch (row.status) {
      _Status.matched => palette.selectedTint,
      _Status.noMatch => palette.secondary,
      _Status.updated || _Status.written =>
        palette.dark ? const Color(0xFF81DCA9) : const Color(0xFF207749),
      _Status.failed => Theme.of(context).colorScheme.error,
    };
    final canEdit = idle && !row.applied;
    return _surface(
      palette,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            children: [
              Checkbox(
                semanticLabel: '选择 ${row.track.title}',
                value: row.selected,
                onChanged: canEdit
                    ? (value) => setState(() => row.selected = value ?? false)
                    : null,
              ),
              SizedBox.square(
                dimension: 54,
                child: MusicArtwork(
                  title: title,
                  subtitle: row.value('artist'),
                  path:
                      (row.includeArtwork ? row.artworkPath : null) ??
                      row.track.artworkPath,
                  borderRadius: 12,
                  thumbnailSize: 54,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.secondary),
                    ),
                    Text(
                      '原始：${row.track.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.secondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: row.expanded ? '收起草稿' : '预览与编辑',
                icon: Icon(
                  row.expanded ? Icons.expand_less : Icons.expand_more,
                ),
                onPressed: () => setState(() => row.expanded = !row.expanded),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(row.status.icon, size: 15, color: color),
              Text(row.status.label, style: TextStyle(color: color)),
              if (_write && !MusicBatchTags.supportsFileTags(row.track))
                const Text('音频文件不可写'),
            ],
          ),
          if (row.message.isNotEmpty)
            Text(
              row.message,
              style: TextStyle(color: palette.secondary, fontSize: 12),
            ),
          if (row.expanded) _editor(row, canEdit),
        ],
      ),
      selected: row.selected,
    );
  }

  Widget _editor(_Candidate row, bool enabled) => LayoutBuilder(
    builder: (context, constraints) {
      final columns =
          constraints.maxWidth >= 560 &&
              MediaQuery.textScalerOf(context).scale(1) < 1.6
          ? 3
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final MapEntry(key: key, value: label) in _fields.entries)
            SizedBox(
              width: key == 'lyrics' ? constraints.maxWidth : width,
              child: TextFormField(
                key: ValueKey((row.track.identity, key)),
                initialValue: row.value(key),
                enabled: enabled,
                decoration: InputDecoration(labelText: label, isDense: true),
                maxLines: key == 'lyrics' ? 3 : 1,
                keyboardType: key == 'year' || key == 'trackNumber'
                    ? TextInputType.number
                    : null,
                inputFormatters: key == 'year' || key == 'trackNumber'
                    ? [FilteringTextInputFormatter.digitsOnly]
                    : null,
                onChanged: (value) => setState(() => row.tags[key] = value),
              ),
            ),
          if (row.artworkReference != null)
            FilterChip(
              label: const Text('使用候选封面'),
              selected: row.includeArtwork,
              onSelected: enabled
                  ? (value) => setState(() => row.includeArtwork = value)
                  : null,
            ),
        ],
      );
    },
  );
}
