import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_form_dialog.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/music_batch_tags.dart';
import '../application/music_lookup_provider.dart';
import '../application/music_providers.dart';
import '../domain/music_library.dart';
import '../domain/music_lookup.dart';

enum _MetadataWork { reading, searching, saving }

Future<void> showMusicMetadataDialog(BuildContext context, MusicTrack track) =>
    showDialog<void>(
      context: context,
      builder: (_) => _MusicMetadataDialog(track),
    );

class _MusicMetadataDialog extends ConsumerStatefulWidget {
  const _MusicMetadataDialog(this.track);
  final MusicTrack track;

  @override
  ConsumerState<_MusicMetadataDialog> createState() =>
      _MusicMetadataDialogState();
}

class _MusicMetadataDialogState extends ConsumerState<_MusicMetadataDialog> {
  late final _fields = <String, TextEditingController>{
    'title': TextEditingController(text: widget.track.title),
    'artist': TextEditingController(text: widget.track.artist),
    'album': TextEditingController(text: widget.track.album),
    'genre': TextEditingController(text: widget.track.genre),
    'year': TextEditingController(text: widget.track.year?.toString()),
    'trackNumber': TextEditingController(
      text: widget.track.trackNumber?.toString(),
    ),
    'lyrics': TextEditingController(),
  };
  final _feedback = GlobalKey();
  MusicLookupProvider _metadataProvider = MusicLookupProvider.musicBrainz;
  MusicLookupProvider? _resultProvider;
  List<MusicLookupCandidate> _candidates = const [];
  ScanCancellation? _lookupCancellation;
  String? _message;
  _MetadataWork? _work;
  bool _writeFile = false, _saved = false;

  @override
  void dispose() {
    _lookupCancellation?.cancel();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _do(
    _MetadataWork work,
    Future<void> Function() action,
    String failure, {
    bool revealFeedback = false,
  }) async {
    if (_work != null) return;
    setState(() {
      _work = work;
      _message = null;
    });
    try {
      await action();
    } on ScanCancelled {
      // Closing the editor cancels its explicit lookup.
    } catch (error) {
      if (mounted) {
        _message = error is SourceFailure ? error.message : failure;
      }
    } finally {
      if (mounted) {
        setState(() => _work = null);
        if (revealFeedback) _revealFeedback();
      }
    }
  }

  void _revealFeedback() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final feedback = _feedback.currentContext;
      if (!mounted || feedback == null) return;
      Scrollable.ensureVisible(
        feedback,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
      );
    });
  }

  String _value(String field) => _fields[field]!.text.trim();

  String? _optionalValue(String field) {
    final value = _value(field);
    return value.isEmpty ? null : value;
  }

  void _clearCandidates() {
    _resultProvider = null;
    _candidates = const [];
  }

  void _search(MusicLookupProvider provider) => _do(
    _MetadataWork.searching,
    () async {
      _clearCandidates();
      final title = _value('title');
      if (title.isEmpty) {
        _message = '请输入歌曲名后再查询。';
        return;
      }
      final cancellation = ScanCancellation();
      _lookupCancellation = cancellation;
      try {
        final result = await ref
            .read(musicLookupClientProvider)
            .search(
              provider,
              MusicLookupQuery(
                title: title,
                artist: _optionalValue('artist'),
                album: _optionalValue('album'),
              ),
              cancellation: cancellation,
            );
        if (!mounted || cancellation.isCancelled) return;
        _resultProvider = provider;
        _candidates = provider == MusicLookupProvider.lrclib
            ? result
                  .where((item) => item.lyrics?.trim().isNotEmpty == true)
                  .toList()
            : result;
        if (_candidates.isEmpty) {
          _message = provider == MusicLookupProvider.lrclib
              ? '未找到匹配的歌词。'
              : '未找到匹配的音乐资料。';
        }
      } finally {
        _lookupCancellation = null;
      }
    },
    '在线查询失败，请重试。',
    revealFeedback: true,
  );

  void _applyCandidate(
    MusicLookupCandidate candidate,
    MusicLookupProvider provider,
  ) {
    if (_work != null) return;
    final isLyrics = provider == MusicLookupProvider.lrclib;
    setState(() {
      final fields = isLyrics
          ? {'lyrics': candidate.lyrics}
          : {
              'title': candidate.title,
              'artist': candidate.artist,
              'album': candidate.album,
              'genre': candidate.genre,
              'year': candidate.year,
              'trackNumber': candidate.trackNumber,
            };
      for (final entry in fields.entries) {
        final value = entry.value?.toString().trim();
        if (value != null && value.isNotEmpty) _fields[entry.key]!.text = value;
      }
      _clearCandidates();
      _message = isLyrics ? '歌词已填入编辑器。播放时优先显示同名 .lrc 或 .txt 文件。' : '资料已填入编辑器。';
    });
  }

  void _loadTags() => _do(_MetadataWork.reading, () async {
    _clearCandidates();
    final repository = ref.read(musicRepositoryProvider);
    final tags = await repository.embeddedTags(widget.track);
    final lyrics = await repository.lyrics(widget.track);
    if (!mounted) return;
    if (tags == null && lyrics == null) {
      _message = '未读到音频内嵌标签或歌词。';
      return;
    }
    for (final entry in {
      'title': tags?.title,
      'artist': tags?.artist,
      'album': tags?.album,
      'genre': tags?.genre,
      'year': tags?.year,
      'trackNumber': tags?.trackNumber,
      'lyrics': lyrics,
    }.entries) {
      if (entry.value != null) {
        _fields[entry.key]!.text = entry.value.toString();
      }
    }
  }, '读取音频标签失败，请重试。');

  void _save() => _do(
    _MetadataWork.saving,
    () async {
      final title = _fields['title']!.text.trim();
      if (title.isEmpty) {
        _message = '请输入歌曲名。';
        return;
      }
      final tags = <String, Object?>{'title': title};
      for (final key in ['artist', 'album', 'genre', 'lyrics']) {
        final value = _fields[key]!.text.trim();
        if (value.isNotEmpty) tags[key] = value;
      }
      for (final key in ['year', 'trackNumber']) {
        final value = _fields[key]!.text.trim();
        if (value.isEmpty) continue;
        final number = int.tryParse(value);
        if (number == null || number <= 0) {
          _message = '年份和曲序须为正整数。';
          return;
        }
        tags[key] = number;
      }
      if (_writeFile) {
        final result = await ref
            .read(musicBatchTagsProvider)
            .apply(widget.track, tags, writeFileTags: true);
        if (!mounted) return;
        _saved = true;
        final status = result.didWriteFile
            ? '已更新媒体库并写入音频文件。'
            : '已更新媒体库。音频文件未写入。';
        final warning = result.warning;
        _message = warning == null ? status : '$status\n$warning';
      } else {
        await ref.read(musicRepositoryProvider).supplement(widget.track, tags);
        if (mounted) Navigator.pop(context);
      }
    },
    '音乐资料保存失败，请重试。',
    revealFeedback: true,
  );

  @override
  Widget build(BuildContext context) {
    final idle = _work == null && !_saved;
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    const fields = {
      'title': '歌曲名',
      'artist': '艺术家',
      'album': '专辑',
      'genre': '流派',
      'year': '年份',
      'trackNumber': '曲序',
      'lyrics': '歌词',
    };
    Widget field(String name, String label) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        key: ValueKey('music-tag-$name'),
        controller: _fields[name],
        enabled: idle,
        maxLines: name == 'lyrics' ? 3 : 1,
        decoration: InputDecoration(labelText: label),
        onChanged: name == 'title' || name == 'artist' || name == 'album'
            ? (_) {
                if (_resultProvider != null || _message != null) {
                  setState(() {
                    _clearCandidates();
                    _message = null;
                  });
                }
              }
            : null,
      ),
    );

    return PopScope(
      canPop: _work != _MetadataWork.saving,
      child: AppFormDialog(
        title: '补充音乐标签',
        subtitle: '保存后更新 ReelNest 媒体库。',
        maxWidth: 580,
        primaryLabel: _writeFile ? '保存并写入文件' : '保存到媒体库',
        cancelLabel: _saved ? '关闭' : '取消',
        primaryEnabled: idle,
        primaryKey: const ValueKey('music-tag-save'),
        onPrimary: _save,
        busy: _work == _MetadataWork.saving,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final name in ['title', 'artist', 'album'])
              field(name, fields[name]!),
            _lookupActions(palette, idle),
            const SizedBox(height: 10),
            Semantics(
              key: _feedback,
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_work == _MetadataWork.searching ||
                      _work == _MetadataWork.reading)
                    const LinearProgressIndicator(),
                  if (_message case final value?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(value),
                    ),
                  if (_resultProvider case final provider?
                      when _candidates.isNotEmpty)
                    Text(
                      '${provider.label} · ${_candidates.length} 条结果',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                ],
              ),
            ),
            if (_resultProvider case final provider?)
              for (final candidate in _candidates)
                _MusicCandidateRow(
                  candidate: candidate,
                  lyricsOnly: provider == MusicLookupProvider.lrclib,
                  palette: palette,
                  onSelect: idle
                      ? () => _applyCandidate(candidate, provider)
                      : null,
                ),
            for (final name in ['genre', 'year', 'trackNumber', 'lyrics'])
              field(name, fields[name]!),
            if (MusicBatchTags.supportsFileTags(widget.track))
              CheckboxListTile(
                key: const ValueKey('music-tag-write-file'),
                value: _writeFile,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('写入音频文件'),
                subtitle: const Text('启用后，保存会修改该音频文件的标签。'),
                onChanged: idle
                    ? (value) => setState(() => _writeFile = value ?? false)
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _lookupActions(SourceSheetPalette palette, bool idle) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.card,
      border: Border.all(color: palette.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '点击查询会将上方的歌曲名、艺术家和专辑发送给所选资料服务或 LRCLIB。',
            style: TextStyle(fontSize: 12, color: palette.secondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppMenuControl<MusicLookupProvider>(
                key: const ValueKey('music-tag-provider'),
                value: _metadataProvider,
                label: _metadataProvider.label,
                tooltip: '选择音乐资料来源',
                enabled: idle,
                values: const [
                  MusicLookupProvider.musicBrainz,
                  MusicLookupProvider.iTunes,
                ],
                itemLabel: (provider) => provider.label,
                onSelected: (value) {
                  if (value == _metadataProvider) return;
                  setState(() {
                    _metadataProvider = value;
                    _clearCandidates();
                    _message = null;
                  });
                },
              ),
              SourceSheetButton(
                key: const ValueKey('music-tag-search'),
                label: '查询资料',
                icon: const Icon(Icons.search),
                onPressed: idle ? () => _search(_metadataProvider) : null,
              ),
              SourceSheetButton(
                key: const ValueKey('music-tag-search-lyrics'),
                label: '查询歌词',
                icon: const Icon(Icons.lyrics_outlined),
                onPressed: idle
                    ? () => _search(MusicLookupProvider.lrclib)
                    : null,
              ),
              if (!widget.track.networkFile)
                SourceSheetButton(
                  label: '读取本地标签与歌词',
                  icon: const Icon(Icons.audio_file_outlined),
                  onPressed: idle ? _loadTags : null,
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _MusicCandidateRow extends StatelessWidget {
  const _MusicCandidateRow({
    required this.candidate,
    required this.lyricsOnly,
    required this.palette,
    required this.onSelect,
  });

  final MusicLookupCandidate candidate;
  final bool lyricsOnly;
  final SourceSheetPalette palette;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final detail = [
      candidate.artist,
      candidate.album,
      if (!lyricsOnly) candidate.genre,
      if (!lyricsOnly && candidate.year != null) '${candidate.year} 年',
      if (!lyricsOnly && candidate.trackNumber != null)
        '曲序 ${candidate.trackNumber}',
    ].nonNulls.where((label) => label.isNotEmpty).join(' · ');
    final lyric = candidate.lyrics;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                candidate.title,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (detail.isNotEmpty)
                Text(detail, style: TextStyle(color: palette.secondary)),
              if (lyricsOnly && lyric != null) ...[
                const SizedBox(height: 6),
                Text(
                  candidate.syncedLyrics?.trim().isNotEmpty == true
                      ? '同步歌词'
                      : '纯文本歌词',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Text(lyric, maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: SourceSheetButton(
                  label: lyricsOnly ? '填入歌词' : '填入资料',
                  onPressed: onSelect,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
