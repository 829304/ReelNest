import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:path/path.dart' as p;

import '../../../../player/video_playback_stats.dart';
import '../../../../player/video_engine.dart';
import '../../application/playback_session.dart';
import '../../domain/online_subtitle.dart';
import '../../domain/video_equalizer_settings.dart';
import 'ios_playback_info_sheet.dart';
import 'ios_player_popovers.dart';
import 'ios_subtitle_style_sheet.dart';

Future<void> showIosAudioPopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) {
  unawaited(session.refreshTracks());
  return showIosAnchoredPopover(
    context: context,
    anchorKey: anchorKey,
    title: '音频',
    popoverKey: const ValueKey('ios-player-popover-audio'),
    placement: IosPopoverPlacement.above,
    maxWidth: 268,
    maxHeight: 320,
    builder: (_) => _AudioPopoverContent(session: session),
  );
}

class _AudioPopoverContent extends StatefulWidget {
  const _AudioPopoverContent({required this.session});

  final PlaybackSession session;

  @override
  State<_AudioPopoverContent> createState() => _AudioPopoverContentState();
}

class _AudioPopoverContentState extends State<_AudioPopoverContent> {
  bool _settingsOpen = false;
  bool _equalizerOpen = false;

  PlaybackSession get session => widget.session;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.tracks]),
    builder: (context, _) {
      final state = session.tracks.value;
      final selected = state.audio
          .where((track) => track.id == state.audioId)
          .firstOrNull;
      final boost = state.volumeBoost.isFinite
          ? state.volumeBoost.clamp(1.0, 2.0).toDouble()
          : 1.0;
      final audioDelay = session.timing.audioDelay;
      final equalizer = session.equalizerSettings;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IosPopoverRow(
            key: const ValueKey('ios-player-audio-auto'),
            title: '自动选择',
            subtitle: '由播放器选择默认音轨',
            selected: selected == null,
            onTap: () => unawaited(session.selectAudio(null)),
          ),
          for (final track in state.audio)
            IosPopoverRow(
              key: ValueKey('ios-player-audio-track-${track.id}'),
              title: track.displayName,
              subtitle: 'ID ${track.id}',
              selected: track.id == state.audioId,
              onTap: () => unawaited(session.selectAudio(track.id)),
            ),
          if (state.audio.isEmpty)
            IosPopoverHint(session.loading ? '正在读取音轨…' : '播放器暂未回传音轨列表。'),
          _PopoverExpandableRow(
            key: const ValueKey('ios-player-audio-settings-toggle'),
            title: '音频设置',
            expanded: _settingsOpen,
            onTap: () => setState(() => _settingsOpen = !_settingsOpen),
          ),
          if (_settingsOpen) ...[
            _PopoverAdjustRow(
              title: '音频延迟',
              value:
                  '${audioDelay.abs() < .001 ? '0.0' : '${audioDelay > 0 ? '+' : ''}${audioDelay.toStringAsFixed(1)}'} 秒',
              valueKey: const ValueKey('ios-player-audio-delay-value'),
              minusKey: const ValueKey('ios-player-audio-delay-minus'),
              plusKey: const ValueKey('ios-player-audio-delay-plus'),
              resetKey: const ValueKey('ios-player-audio-delay-reset'),
              minusLabel: '音频快 0.1 秒',
              plusLabel: '音频慢 0.1 秒',
              resetLabel: '重置音频延迟',
              onMinus: () => unawaited(session.audioDelay(audioDelay - .1)),
              onPlus: () => unawaited(session.audioDelay(audioDelay + .1)),
              onReset: () => unawaited(session.audioDelay(0)),
            ),
            _PopoverAdjustRow(
              title: '音量增强',
              value: '${boost.toStringAsFixed(2)}x',
              valueKey: const ValueKey('ios-player-audio-boost-value'),
              minusKey: const ValueKey('ios-player-audio-boost-minus'),
              plusKey: const ValueKey('ios-player-audio-boost-plus'),
              resetKey: const ValueKey('ios-player-audio-boost-reset'),
              minusLabel: '降低音量增强',
              plusLabel: '提高音量增强',
              resetLabel: '重置音量增强',
              onMinus: () => unawaited(session.volumeBoost(boost - .1)),
              onPlus: () => unawaited(session.volumeBoost(boost + .1)),
              onReset: () => unawaited(session.volumeBoost(1)),
            ),
            _PopoverExpandableRow(
              key: const ValueKey('ios-player-audio-equalizer-toggle'),
              title: '均衡器',
              trailing: equalizer.enabled ? equalizer.preset.displayName : '关闭',
              expanded: _equalizerOpen,
              onTap: () => setState(() => _equalizerOpen = !_equalizerOpen),
            ),
            if (_equalizerOpen) ...[
              IosPopoverRow(
                key: const ValueKey('ios-player-audio-equalizer-enable'),
                title: equalizer.enabled ? '关闭均衡器' : '启用均衡器',
                selected: equalizer.enabled,
                onTap: () => unawaited(
                  session.updateEqualizerSettings(enabled: !equalizer.enabled),
                ),
              ),
              for (final preset in VideoEqualizerPreset.values)
                IosPopoverRow(
                  key: ValueKey('ios-player-audio-equalizer-${preset.name}'),
                  title: preset.displayName,
                  subtitle: preset == VideoEqualizerPreset.flat
                      ? '不改变音色'
                      : preset.gainsDB
                            .map(
                              (gain) => gain > 0
                                  ? '+${gain.toInt()}'
                                  : '${gain.toInt()}',
                            )
                            .join(' / '),
                  selected: equalizer.enabled && equalizer.preset == preset,
                  onTap: () => unawaited(
                    session.updateEqualizerSettings(
                      enabled: true,
                      preset: preset,
                    ),
                  ),
                ),
            ],
          ],
        ],
      );
    },
  );
}

Future<void> showIosSubtitlesPopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) async {
  unawaited(session.refreshTracks());
  if (session.item?.remote != null) {
    unawaited(session.refreshServerSubtitles());
  }
  unawaited(session.searchOnlineSubtitles());
  try {
    await showIosAnchoredPopover<void>(
      context: context,
      anchorKey: anchorKey,
      title: '字幕',
      popoverKey: const ValueKey('ios-player-popover-subtitles'),
      placement: IosPopoverPlacement.above,
      maxWidth: 292,
      maxHeight: 360,
      builder: (_) => _SubtitlesPopoverContent(session: session),
    );
  } finally {
    session.cancelOnlineSubtitleSearch();
  }
}

class _SubtitlesPopoverContent extends StatefulWidget {
  const _SubtitlesPopoverContent({required this.session});

  final PlaybackSession session;

  @override
  State<_SubtitlesPopoverContent> createState() =>
      _SubtitlesPopoverContentState();
}

class _SubtitlesPopoverContentState extends State<_SubtitlesPopoverContent> {
  bool _secondary = false;
  bool _embeddedOpen = false;
  bool _serverOpen = false;
  bool _settingsOpen = false;
  bool _onlineOpen = false;

  PlaybackSession get session => widget.session;

  void _selectSubtitle(int? id) {
    if (_secondary) {
      unawaited(session.selectSecondarySubtitle(id));
    } else {
      unawaited(session.selectSubtitle(id));
    }
  }

  List<Widget> _onlineSubtitles() {
    final results = session.onlineSubtitleResults
        .take(20)
        .toList(growable: false);
    final providers =
        'Podnapisi${session.hasOpenSubtitlesKey ? ' · OpenSubtitles' : ''}';
    return [
      IosPopoverRow(
        key: const ValueKey('ios-player-online-subtitle-refresh'),
        title: session.searchingOnlineSubtitles ? '正在搜索在线字幕…' : '刷新在线字幕',
        subtitle: providers,
        selected: false,
        onTap: () {
          if (!session.searchingOnlineSubtitles) {
            unawaited(session.searchOnlineSubtitles());
          }
        },
      ),
      if (session.searchingOnlineSubtitles && results.isEmpty)
        const KeyedSubtree(
          key: ValueKey('ios-player-online-subtitle-searching'),
          child: IosPopoverHint('正在搜索在线字幕…'),
        ),
      if (session.onlineSubtitleError case final error?)
        Padding(
          key: const ValueKey('ios-player-online-subtitle-error'),
          padding: const EdgeInsets.fromLTRB(13, 6, 13, 4),
          child: Text(
            error,
            style: TextStyle(
              color: const Color(0xFFFFC66D),
              fontSize: 11.5,
              height: 1.25,
            ),
          ),
        ),
      if (!session.searchingOnlineSubtitles &&
          results.isEmpty &&
          session.onlineSubtitleError == null)
        const KeyedSubtree(
          key: ValueKey('ios-player-online-subtitle-empty'),
          child: IosPopoverHint('暂无在线字幕结果'),
        ),
      for (final result in results) _onlineSubtitleRow(result),
    ];
  }

  Widget _onlineSubtitleRow(OnlineSubtitleResult result) {
    final downloading = session.downloadingOnlineSubtitleID == result.id;
    final downloaded = session.downloadedOnlineSubtitlePaths.containsKey(
      result.id,
    );
    final busy = session.downloadingOnlineSubtitleID != null;
    final foreground = busy && !downloading
        ? Colors.white.withValues(alpha: .45)
        : Colors.white.withValues(alpha: selectedAlpha(downloaded));
    return Semantics(
      button: true,
      selected: downloaded,
      enabled: !busy,
      label:
          '${result.displayName}，${result.sourceName}，${result.language}，${result.downloads} 次下载',
      child: GestureDetector(
        key: ValueKey('ios-player-online-subtitle-${result.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: busy
            ? null
            : () => unawaited(session.downloadOnlineSubtitle(result)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
          decoration: BoxDecoration(
            color: downloaded ? const Color(0x0CFFFFFF) : null,
            border: const Border(
              bottom: BorderSide(color: Color(0x12FFFFFF), width: .5),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                child: downloading
                    ? const Padding(
                        padding: EdgeInsets.all(3),
                        child: CupertinoActivityIndicator(radius: 6),
                      )
                    : Icon(
                        downloaded
                            ? CupertinoIcons.checkmark
                            : CupertinoIcons.arrow_down,
                        size: 13,
                        color: downloaded
                            ? Colors.white
                            : Colors.white.withValues(alpha: .72),
                      ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      result.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${result.sourceName} · ${result.language} · ${result.downloads} 下载',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .52),
                        fontSize: 10.5,
                        height: 1.18,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double selectedAlpha(bool downloaded) => downloaded ? 1 : .86;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.tracks]),
    builder: (context, _) {
      final state = session.tracks.value;
      final activeId = _secondary
          ? state.secondarySubtitleId
          : state.subtitleId;
      final selected = state.subtitles
          .where((track) => track.id == activeId)
          .firstOrNull;
      final embedded = state.subtitles
          .where((track) => !track.external)
          .toList(growable: false);
      final external = state.subtitles
          .where((track) => track.external)
          .toList(growable: false);
      final serverPaths = session.serverSubtitlePaths;
      final serverPathValues = serverPaths.values.toSet();
      final noExternalSelected =
          selected == null ||
          !selected.external ||
          !serverPathValues.contains(selected.externalFilename);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: _PopoverSegment(
              firstKey: const ValueKey('ios-player-subtitle-primary'),
              firstLabel: '主',
              firstSelected: !_secondary,
              onFirst: () => setState(() => _secondary = false),
              secondKey: const ValueKey('ios-player-subtitle-secondary'),
              secondLabel: '副',
              secondSelected: _secondary,
              onSecond: () => setState(() => _secondary = true),
            ),
          ),
          IosPopoverRow(
            key: const ValueKey('ios-player-subtitle-off'),
            title: '关闭字幕',
            selected:
                (_secondary && state.secondarySubtitleId == null) ||
                (!_secondary && noExternalSelected && state.subtitleId == null),
            onTap: () => _selectSubtitle(null),
          ),
          if (embedded.isNotEmpty) ...[
            _PopoverExpandableRow(
              key: const ValueKey('ios-player-subtitle-embedded-toggle'),
              title: '内封字幕 (${embedded.length})',
              expanded: _embeddedOpen,
              onTap: () => setState(() => _embeddedOpen = !_embeddedOpen),
            ),
            if (_embeddedOpen)
              for (final track in embedded)
                IosPopoverRow(
                  key: ValueKey('ios-player-subtitle-track-${track.id}'),
                  title: track.displayName,
                  subtitle: 'ID ${track.id}',
                  selected: track.id == activeId,
                  onTap: () => _selectSubtitle(track.id),
                ),
          ],
          if (session.item?.remote != null) ...[
            _PopoverExpandableRow(
              key: const ValueKey('ios-player-server-subtitle-toggle'),
              title: '服务器字幕 (${session.serverSubtitles.length})',
              expanded: _serverOpen,
              onTap: () => setState(() => _serverOpen = !_serverOpen),
            ),
            if (session.subtitleError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: IosPopoverHint(session.subtitleError!),
              ),
            IosPopoverRow(
              key: const ValueKey('ios-player-server-subtitle-refresh'),
              title: '刷新服务器字幕',
              subtitle: '重新读取当前媒体可用字幕',
              selected: false,
              onTap: () => unawaited(session.refreshServerSubtitles()),
            ),
            if (_serverOpen)
              for (final stream in session.serverSubtitles)
                IosPopoverRow(
                  key: ValueKey('ios-player-server-subtitle-${stream.key}'),
                  title: stream.displayName,
                  subtitle: stream.language,
                  selected: external.any(
                    (track) =>
                        track.externalFilename != null &&
                        serverPaths[stream.key] != null &&
                        p.equals(
                          track.externalFilename!,
                          serverPaths[stream.key]!,
                        ) &&
                        track.id == activeId,
                  ),
                  onTap: () {
                    if (_secondary) setState(() => _secondary = false);
                    unawaited(session.selectServerSubtitle(stream.key));
                  },
                ),
          ],
          if (session.sidecarSubtitles.isNotEmpty)
            for (final file in session.sidecarSubtitles)
              IosPopoverRow(
                key: ValueKey('ios-player-sidecar-${file.path}'),
                title: file.displayName,
                subtitle: file.languageHint ?? '同目录字幕',
                selected: false,
                onTap: () => unawaited(session.addSubtitle(file.path)),
              ),
          for (final track in external.where(
            (track) =>
                !serverPathValues.contains(track.externalFilename) &&
                !session.sidecarSubtitles.any(
                  (sidecar) =>
                      track.externalFilename != null &&
                      p.equals(sidecar.path, track.externalFilename!),
                ),
          ))
            IosPopoverRow(
              key: ValueKey('ios-player-subtitle-external-${track.id}'),
              title: track.displayName,
              subtitle: '外挂字幕',
              selected: track.id == activeId,
              onTap: () => _selectSubtitle(track.id),
            ),
          _PopoverExpandableRow(
            key: const ValueKey('ios-player-subtitle-settings-toggle'),
            title: '字幕设置',
            expanded: _settingsOpen,
            onTap: () => setState(() => _settingsOpen = !_settingsOpen),
          ),
          if (_settingsOpen) ...[
            _PopoverAdjustRow(
              title: '字幕延迟',
              value:
                  '${state.subtitleDelay.abs() < .001 ? '0.0' : '${state.subtitleDelay > 0 ? '+' : ''}${state.subtitleDelay.toStringAsFixed(1)}'} 秒',
              valueKey: const ValueKey('ios-player-subtitle-delay-value'),
              minusKey: const ValueKey('ios-player-subtitle-delay-minus'),
              plusKey: const ValueKey('ios-player-subtitle-delay-plus'),
              resetKey: const ValueKey('ios-player-subtitle-delay-reset'),
              minusLabel: '字幕快 0.1 秒',
              plusLabel: '字幕慢 0.1 秒',
              resetLabel: '重置字幕延迟',
              onMinus: () =>
                  unawaited(session.subtitleDelay(state.subtitleDelay - .1)),
              onPlus: () =>
                  unawaited(session.subtitleDelay(state.subtitleDelay + .1)),
              onReset: () => unawaited(session.subtitleDelay(0)),
            ),
            _PopoverAdjustRow(
              title: '字幕字号',
              value: '${session.timing.subtitleScale.toStringAsFixed(2)}x',
              valueKey: const ValueKey('ios-player-subtitle-scale-value'),
              minusKey: const ValueKey('ios-player-subtitle-scale-minus'),
              plusKey: const ValueKey('ios-player-subtitle-scale-plus'),
              resetKey: const ValueKey('ios-player-subtitle-scale-reset'),
              minusLabel: '缩小字幕',
              plusLabel: '放大字幕',
              resetLabel: '重置字幕字号',
              onMinus: () => unawaited(
                session.subtitleScale(session.timing.subtitleScale - .05),
              ),
              onPlus: () => unawaited(
                session.subtitleScale(session.timing.subtitleScale + .05),
              ),
              onReset: () => unawaited(session.subtitleScale(1)),
            ),
            _PopoverAdjustRow(
              title: '字幕位置',
              value: '${session.timing.subtitlePosition.round()}%',
              valueKey: const ValueKey('ios-player-subtitle-position-value'),
              minusKey: const ValueKey('ios-player-subtitle-position-minus'),
              plusKey: const ValueKey('ios-player-subtitle-position-plus'),
              resetKey: const ValueKey('ios-player-subtitle-position-reset'),
              minusLabel: '字幕上移',
              plusLabel: '字幕下移',
              resetLabel: '重置字幕位置',
              onMinus: () => unawaited(
                session.subtitlePosition(session.timing.subtitlePosition - 5),
              ),
              onPlus: () => unawaited(
                session.subtitlePosition(session.timing.subtitlePosition + 5),
              ),
              onReset: () => unawaited(session.subtitlePosition(100)),
            ),
            IosPopoverRow(
              key: const ValueKey('ios-player-subtitle-style'),
              title: '字幕样式',
              subtitle: session.subtitleStyle.fontName ?? '字体、颜色与描边',
              selected: false,
              onTap: () => unawaited(
                showIosSubtitleStyleSheet(context: context, session: session),
              ),
            ),
          ],
          if (state.subtitles.isEmpty && session.loading)
            const IosPopoverHint('正在读取字幕…'),
          _PopoverExpandableRow(
            key: const ValueKey('ios-player-online-subtitles-toggle'),
            title: '在线字幕',
            trailing: session.searchingOnlineSubtitles
                ? '搜索中…'
                : session.onlineSubtitleResults.isEmpty
                ? null
                : '${session.onlineSubtitleResults.length} 条',
            expanded: _onlineOpen,
            onTap: () => setState(() => _onlineOpen = !_onlineOpen),
          ),
          if (_onlineOpen) ..._onlineSubtitles(),
        ],
      );
    },
  );
}

enum IosSettingsPopoverAction { screenshot }

Future<IosSettingsPopoverAction?> showIosSettingsPopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) => showIosAnchoredPopover<IosSettingsPopoverAction>(
  context: context,
  anchorKey: anchorKey,
  title: '更多设置',
  popoverKey: const ValueKey('ios-player-popover-settings'),
  placement: IosPopoverPlacement.above,
  maxWidth: 284,
  maxHeight: 430,
  builder: (_) => _SettingsPopoverContent(session: session),
);

class _SettingsPopoverContent extends StatefulWidget {
  const _SettingsPopoverContent({required this.session});

  final PlaybackSession session;

  @override
  State<_SettingsPopoverContent> createState() =>
      _SettingsPopoverContentState();
}

class _SettingsPopoverContentState extends State<_SettingsPopoverContent> {
  bool _qualityOpen = false;
  bool _statsOpen = false;

  PlaybackSession get session => widget.session;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.precision]),
    builder: (context, _) {
      final qualities = session.qualityOptions;
      final loop = session.precision.value.loop;
      final loopSubtitle = loop.hasRange
          ? '已启用 · 点按重新设置'
          : loop.start == null
          ? '点按设置 A 点'
          : '已设 A 点 · 点按设置 B 点';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (qualities.length > 1) ...[
            _PopoverExpandableRow(
              key: const ValueKey('ios-player-settings-quality'),
              title: '清晰度',
              trailing: session.quality.label,
              expanded: _qualityOpen,
              onTap: () => setState(() => _qualityOpen = !_qualityOpen),
            ),
            if (_qualityOpen)
              for (final option in qualities)
                IosPopoverRow(
                  key: ValueKey('ios-player-quality-${option.id}'),
                  title: option.label,
                  subtitle: option.detail,
                  selected: option.id == session.quality.id,
                  onTap: () => unawaited(session.selectQuality(option)),
                ),
          ],
          IosPopoverRow(
            key: const ValueKey('ios-player-settings-ab-loop'),
            title: 'A-B 循环',
            subtitle: loopSubtitle,
            selected: loop.hasRange,
            onTap: () => unawaited(session.cycleABLoop()),
          ),
          if (loop.start != null || loop.end != null)
            IosPopoverRow(
              key: const ValueKey('ios-player-settings-ab-clear'),
              title: '清除 A-B 循环',
              subtitle: '取消当前区间循环',
              selected: false,
              onTap: () => unawaited(session.clearABLoop()),
            ),
          IosPopoverRow(
            key: const ValueKey('ios-player-settings-frame-back'),
            title: '上一帧',
            subtitle: '逐帧后退',
            selected: false,
            onTap: () => unawaited(session.stepFrame(backward: true)),
          ),
          IosPopoverRow(
            key: const ValueKey('ios-player-settings-frame-forward'),
            title: '下一帧',
            subtitle: '逐帧前进',
            selected: false,
            onTap: () => unawaited(session.stepFrame()),
          ),
          IosPopoverRow(
            key: const ValueKey('ios-player-settings-info'),
            title: '播放信息',
            subtitle: '条目、画质、轨道与画面',
            selected: false,
            onTap: () => unawaited(
              showIosPlaybackInfoSheet(context: context, session: session),
            ),
          ),
          IosPopoverRow(
            key: const ValueKey('ios-player-settings-screenshot'),
            title: '截图',
            subtitle: '保存当前画面到相册',
            selected: false,
            onTap: () =>
                Navigator.of(context).pop(IosSettingsPopoverAction.screenshot),
          ),
          _PopoverExpandableRow(
            key: const ValueKey('ios-player-settings-stats'),
            title: '播放统计',
            expanded: _statsOpen,
            onTap: () => setState(() => _statsOpen = !_statsOpen),
          ),
          if (_statsOpen) _StatsPopoverContent(session: session),
          IosPopoverRow(
            key: const ValueKey('ios-player-restart'),
            title: '从头播放',
            subtitle: '回到影片开头',
            selected: false,
            onTap: () {
              if (session.loading || session.engine == null) return;
              Navigator.of(context).pop();
              unawaited(session.seek(Duration.zero));
            },
          ),
        ],
      );
    },
  );
}

class _PopoverSegment extends StatelessWidget {
  const _PopoverSegment({
    required this.firstKey,
    required this.firstLabel,
    required this.firstSelected,
    required this.onFirst,
    required this.secondKey,
    required this.secondLabel,
    required this.secondSelected,
    required this.onSecond,
  });

  final Key firstKey, secondKey;
  final String firstLabel, secondLabel;
  final bool firstSelected, secondSelected;
  final VoidCallback onFirst, onSecond;

  Widget _item(Key key, String label, bool selected, VoidCallback onTap) =>
      Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? const Color(0x33FFFFFF) : null,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: selected ? 1 : .62),
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: const Color(0x1FFFFFFF),
      borderRadius: BorderRadius.circular(17),
    ),
    child: Row(
      children: [
        _item(firstKey, firstLabel, firstSelected, onFirst),
        _item(secondKey, secondLabel, secondSelected, onSecond),
      ],
    ),
  );
}

class _PopoverExpandableRow extends StatelessWidget {
  const _PopoverExpandableRow({
    required this.title,
    required this.expanded,
    required this.onTap,
    this.trailing,
    super.key,
  });

  final String title;
  final bool expanded;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Color(0x12FFFFFF), width: .5),
          ),
        ),
        child: Row(
          children: [
            Icon(
              expanded
                  ? CupertinoIcons.chevron_down
                  : CupertinoIcons.chevron_right,
              size: 15,
              color: const Color(0x99FFFFFF),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: const TextStyle(
                  color: Color(0x99FFFFFF),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PopoverAdjustRow extends StatelessWidget {
  const _PopoverAdjustRow({
    required this.title,
    required this.value,
    required this.valueKey,
    required this.minusKey,
    required this.plusKey,
    required this.resetKey,
    required this.minusLabel,
    required this.plusLabel,
    required this.resetLabel,
    required this.onMinus,
    required this.onPlus,
    required this.onReset,
  });

  final String title, value, minusLabel, plusLabel, resetLabel;
  final Key valueKey, minusKey, plusKey, resetKey;
  final VoidCallback onMinus, onPlus, onReset;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 36),
    padding: const EdgeInsets.fromLTRB(13, 4, 7, 4),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Color(0x12FFFFFF), width: .5)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
        _PopoverStepButton(
          key: minusKey,
          icon: CupertinoIcons.minus,
          label: minusLabel,
          onTap: onMinus,
        ),
        SizedBox(
          width: 54,
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        _PopoverStepButton(
          key: plusKey,
          icon: CupertinoIcons.plus,
          label: plusLabel,
          onTap: onPlus,
        ),
        _PopoverStepButton(
          key: resetKey,
          icon: CupertinoIcons.arrow_counterclockwise,
          label: resetLabel,
          onTap: onReset,
        ),
      ],
    ),
  );
}

class _PopoverStepButton extends StatelessWidget {
  const _PopoverStepButton({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(28),
      onPressed: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 13, color: Colors.white),
      ),
    ),
  );
}

class _StatsPopoverContent extends StatefulWidget {
  const _StatsPopoverContent({required this.session});

  final PlaybackSession session;

  @override
  State<_StatsPopoverContent> createState() => _StatsPopoverContentState();
}

class _StatsPopoverContentState extends State<_StatsPopoverContent> {
  late final VideoStatsSampler _sampler;
  VideoEngine? _engine;
  Object? _resourceKey;

  PlaybackSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    _sampler = VideoStatsSampler();
    session.addListener(_onSessionChanged);
    _syncBinding();
  }

  @override
  void dispose() {
    session.removeListener(_onSessionChanged);
    _sampler.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _syncBinding();
    setState(() {});
  }

  void _syncBinding() {
    final engine =
        session.loading || session.error != null || session.item == null
        ? null
        : session.engine;
    final resourceKey = engine == null ? null : session.item;
    if (identical(engine, _engine) && identical(resourceKey, _resourceKey)) {
      return;
    }
    _engine = engine;
    _resourceKey = resourceKey;
    _sampler.bind(engine, resourceKey: resourceKey);
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<VideoPlaybackStats>(
    valueListenable: _sampler,
    builder: (context, stats, _) {
      final available = session.engine != null && session.error == null;
      final stateLabel = session.loading
          ? '正在载入'
          : !available
          ? '暂不可用'
          : session.clock.buffering
          ? '正在缓冲'
          : session.clock.playing
          ? '播放中'
          : '已暂停';
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 6.0;
            final half = (constraints.maxWidth - gap) / 2;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '约每秒采样 · 只读',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .52),
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                      Container(
                        key: const ValueKey('ios-player-stats-state'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x16FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          stateLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: gap,
                  runSpacing: 5,
                  children: [
                    SizedBox(
                      width: half,
                      child: _StatTile(
                        key: const ValueKey('ios-player-stats-fps'),
                        title: '输出 FPS（估算）',
                        value: _fps(stats),
                      ),
                    ),
                    SizedBox(
                      width: half,
                      child: _StatTile(
                        key: const ValueKey('ios-player-stats-decoder-drops'),
                        title: '解码器丢帧',
                        value: _count(stats.decoderDroppedFrames),
                      ),
                    ),
                    SizedBox(
                      width: half,
                      child: _StatTile(
                        key: const ValueKey('ios-player-stats-output-drops'),
                        title: '视频输出丢帧',
                        value: _count(stats.outputDroppedFrames),
                      ),
                    ),
                    SizedBox(
                      width: half,
                      child: _StatTile(
                        key: const ValueKey('ios-player-stats-hwdec'),
                        title: '实际解码',
                        value: _hardwareDecoder(stats),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (stats.renderPasses.isEmpty)
                  _StatRow(
                    key: const ValueKey('ios-player-stats-vo'),
                    title: 'VO 渲染 pass',
                    value: '-- · 当前 VO 未提供统计',
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 3, 2, 5),
                    child: Text(
                      'VO 渲染 pass · 仅显示已返回项，非整帧或 GPU 总耗时',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .5),
                        fontSize: 10,
                      ),
                    ),
                  ),
                  for (
                    var index = 0;
                    index < stats.renderPasses.length;
                    index++
                  )
                    _StatRow(
                      key: ValueKey('ios-player-stats-vo-$index'),
                      title: _safePassName(stats.renderPasses[index].name),
                      value: _renderPass(stats.renderPasses[index]),
                    ),
                ],
                _StatRow(
                  key: const ValueKey('ios-player-stats-cache'),
                  title: '前向缓存（估算）',
                  value: _forwardCache(stats),
                ),
                _StatRow(
                  key: const ValueKey('ios-player-stats-avsync'),
                  title: 'AV 同步偏差',
                  value: _avSync(stats),
                ),
              ],
            );
          },
        ),
      );
    },
  );

  String _fps(VideoPlaybackStats stats) {
    final value = stats.estimatedFps;
    if (value == null || !value.isFinite || value < 0) return '--';
    return '${value.toStringAsFixed(2)} FPS（估算）';
  }

  String _count(int? value) => value == null || value < 0 ? '--' : '$value';

  String _hardwareDecoder(VideoPlaybackStats stats) {
    final value = stats.hardwareDecoder?.trim();
    if (value == null || value.isEmpty) return '--';
    if (value.toLowerCase() == 'no') return '软件解码';
    if (_looksLikeLocation(value)) return '--';
    return _singleLine(value, maximum: 48);
  }

  String _forwardCache(VideoPlaybackStats stats) {
    final bytes = stats.forwardCacheBytes;
    final seconds = stats.forwardCacheSeconds;
    final byteText = bytes == null || bytes < 0 ? '--' : _formatBytes(bytes);
    final durationText = seconds == null || !seconds.isFinite || seconds < 0
        ? '--'
        : '约 ${seconds.toStringAsFixed(1)} s';
    return '字节 $byteText · 时长 $durationText';
  }

  String _avSync(VideoPlaybackStats stats) {
    final seconds = stats.avSyncSeconds;
    if (seconds == null || !seconds.isFinite) return '--';
    final milliseconds = seconds * 1000;
    final prefix = milliseconds > 0 ? '+' : '';
    return '$prefix${milliseconds.toStringAsFixed(1)} ms';
  }

  String _renderPass(VideoRenderPass pass) => [
    '最近 ${_milliseconds(pass.lastMilliseconds)}',
    '平均 ${_milliseconds(pass.averageMilliseconds)}',
    '峰值 ${_milliseconds(pass.peakMilliseconds)}',
  ].join(' · ');

  String _milliseconds(double? value) {
    if (value == null || !value.isFinite || value < 0) return '--';
    final digits = value < 10 ? 3 : 2;
    return '${value.toStringAsFixed(digits)} ms';
  }

  String _safePassName(String value) {
    final clean = value.trim();
    if (clean.isEmpty || _looksLikeLocation(clean)) return '未命名 pass';
    return _singleLine(clean, maximum: 40);
  }

  bool _looksLikeLocation(String value) =>
      value.contains('://') || value.contains('/') || value.contains(r'\');

  String _singleLine(String value, {required int maximum}) {
    final clean = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    return clean.length <= maximum ? clean : '${clean.substring(0, maximum)}…';
  }

  String _formatBytes(int value) {
    if (value <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = value.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.title, required this.value, super.key});

  final String title, value;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 3),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0x0DFFFFFF),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .6),
              fontSize: 10.5,
              height: 1.22,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.22,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.title, required this.value, super.key});

  final String title, value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0x0DFFFFFF),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: .58),
            fontSize: 10,
            height: 1.18,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            height: 1.2,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
