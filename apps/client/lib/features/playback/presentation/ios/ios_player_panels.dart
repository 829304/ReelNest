import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:path/path.dart' as p;

import '../../../../player/video_engine.dart';
import '../../../../player/video_playback_stats.dart';
import '../../application/playback_session.dart';

enum IosPlayerPanelKind { audio, subtitles, speed, quality, stats }

/// Playback speed presets shared with the desktop control (0.5x–3.0x).
const iosPlayerPlaybackRatePresets = <double>[
  .5,
  .75,
  1,
  1.25,
  1.5,
  1.75,
  2,
  2.5,
  3,
];

/// Formats a playback rate as `0.5x` / `0.75x` / `1.25x` / `1.0x`.
String formatIosPlaybackRate(double rate) {
  final value = rate.isFinite ? rate.clamp(.5, 3.0).toDouble() : 1.0;
  final hundredths = (value * 100).round();
  final text = hundredths % 10 == 0
      ? (hundredths / 100).toStringAsFixed(1)
      : (hundredths / 100).toStringAsFixed(2);
  return '${text}x';
}

Future<void> showIosPlayerPanel(
  BuildContext context, {
  required IosPlayerPanelKind kind,
  required PlaybackSession session,
}) => showCupertinoModalPopup<void>(
  context: context,
  barrierColor: const Color(0x66000000),
  builder: (_) => _IosPlayerPanelSheet(kind: kind, session: session),
);

String _panelTitle(IosPlayerPanelKind kind) => switch (kind) {
  IosPlayerPanelKind.audio => '音轨',
  IosPlayerPanelKind.subtitles => '字幕',
  IosPlayerPanelKind.speed => '倍速',
  IosPlayerPanelKind.quality => '清晰度',
  IosPlayerPanelKind.stats => '播放统计',
};

class _IosPlayerPanelSheet extends StatefulWidget {
  const _IosPlayerPanelSheet({required this.kind, required this.session});

  final IosPlayerPanelKind kind;
  final PlaybackSession session;

  @override
  State<_IosPlayerPanelSheet> createState() => _IosPlayerPanelSheetState();
}

class _IosPlayerPanelSheetState extends State<_IosPlayerPanelSheet> {
  PlaybackSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    if (widget.kind != IosPlayerPanelKind.stats &&
        widget.kind != IosPlayerPanelKind.speed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(session.refreshTracks());
        if (widget.kind == IosPlayerPanelKind.subtitles &&
            session.item?.remote != null) {
          unawaited(session.refreshServerSubtitles());
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height = math.min(
      media.size.height * .68,
      widget.kind == IosPlayerPanelKind.stats ? 560.0 : 520.0,
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        key: ValueKey('ios-player-panel-${widget.kind.name}'),
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xF21A1A1C),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: const Border(
            top: BorderSide(color: Color(0x33FFFFFF), width: .8),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 30,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _panelTitle(widget.kind),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    CupertinoButton(
                      key: const ValueKey('ios-player-panel-close'),
                      padding: EdgeInsets.zero,
                      minimumSize: const Size.square(36),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 28,
                        color: Color(0x99FFFFFF),
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: .6, color: const Color(0x24FFFFFF)),
              Expanded(
                child: switch (widget.kind) {
                  IosPlayerPanelKind.stats => _IosPlayerStatsPanel(
                    session: session,
                  ),
                  _ => AnimatedBuilder(
                    animation: Listenable.merge([
                      session,
                      session.tracks,
                      session.playbackRate,
                    ]),
                    builder: (context, _) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: switch (widget.kind) {
                          IosPlayerPanelKind.audio => _audio(context),
                          IosPlayerPanelKind.subtitles => _subtitles(context),
                          IosPlayerPanelKind.speed => _speed(context),
                          _ => _quality(context),
                        },
                      ),
                    ),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _audio(BuildContext context) {
    final state = session.tracks.value;
    final selected = state.audio
        .where((track) => track.id == state.audioId)
        .firstOrNull;
    return [
      _IosPanelRow(
        key: const ValueKey('ios-player-audio-auto'),
        title: '自动选择',
        subtitle: '由播放器选择默认音轨',
        selected: selected == null,
        onTap: () => unawaited(session.selectAudio(null)),
      ),
      for (final track in state.audio)
        _IosPanelRow(
          key: ValueKey('ios-player-audio-track-${track.id}'),
          title: track.displayName,
          subtitle: 'ID ${track.id}',
          selected: track.id == state.audioId,
          onTap: () => unawaited(session.selectAudio(track.id)),
        ),
      if (state.audio.isEmpty)
        _IosPanelHint(session.loading ? '正在读取音轨…' : '播放器暂未回传音轨列表。'),
    ];
  }

  List<Widget> _subtitles(BuildContext context) {
    final state = session.tracks.value;
    final selected = state.subtitles
        .where((track) => track.id == state.subtitleId)
        .firstOrNull;
    final embedded = state.subtitles
        .where((track) => !track.external)
        .toList(growable: false);
    final external = state.subtitles
        .where((track) => track.external)
        .toList(growable: false);
    final delay = state.subtitleDelay;
    final serverPaths = session.serverSubtitlePaths;
    final serverPathValues = serverPaths.values.toSet();
    final noExternalSelected =
        selected == null ||
        !selected.external ||
        !serverPathValues.contains(selected.externalFilename);
    return [
      _IosPanelRow(
        key: const ValueKey('ios-player-subtitle-off'),
        title: '关闭字幕',
        selected: noExternalSelected && state.subtitleId == null,
        onTap: () => unawaited(session.selectSubtitle(null)),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                '字幕延迟',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            _IosPanelAdjustButton(
              key: const ValueKey('ios-player-subtitle-delay-minus'),
              icon: CupertinoIcons.minus,
              label: '字幕快 0.1 秒',
              onTap: () => unawaited(session.subtitleDelay(delay - .1)),
            ),
            SizedBox(
              width: 64,
              child: Text(
                '${delay.abs() < .001 ? '0.0' : '${delay > 0 ? '+' : ''}${delay.toStringAsFixed(1)}'} 秒',
                key: const ValueKey('ios-player-subtitle-delay-value'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _IosPanelAdjustButton(
              key: const ValueKey('ios-player-subtitle-delay-plus'),
              icon: CupertinoIcons.plus,
              label: '字幕慢 0.1 秒',
              onTap: () => unawaited(session.subtitleDelay(delay + .1)),
            ),
            _IosPanelAdjustButton(
              key: const ValueKey('ios-player-subtitle-delay-reset'),
              icon: CupertinoIcons.arrow_counterclockwise,
              label: '重置字幕延迟',
              onTap: () => unawaited(session.subtitleDelay(0)),
            ),
          ],
        ),
      ),
      if (embedded.isNotEmpty) _IosPanelSection('内嵌字幕'),
      for (final track in embedded)
        _IosPanelRow(
          key: ValueKey('ios-player-subtitle-track-${track.id}'),
          title: track.displayName,
          subtitle: 'ID ${track.id}',
          selected: track.id == state.subtitleId,
          onTap: () => unawaited(session.selectSubtitle(track.id)),
        ),
      if (session.item?.remote != null) ...[
        _IosPanelSection('服务器字幕'),
        if (session.subtitleError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _IosPanelHint(session.subtitleError!),
          ),
        for (final stream in session.serverSubtitles)
          _IosPanelRow(
            key: ValueKey('ios-player-server-subtitle-${stream.key}'),
            title: stream.displayName,
            subtitle: stream.language,
            selected: external.any(
              (track) =>
                  track.externalFilename != null &&
                  serverPaths[stream.key] != null &&
                  p.equals(track.externalFilename!, serverPaths[stream.key]!) &&
                  track.id == state.subtitleId,
            ),
            onTap: () => unawaited(session.selectServerSubtitle(stream.key)),
          ),
        _IosPanelRow(
          key: const ValueKey('ios-player-server-subtitle-refresh'),
          title: '刷新服务器字幕',
          subtitle: '重新读取当前媒体可用字幕',
          selected: false,
          onTap: () => unawaited(session.refreshServerSubtitles()),
        ),
      ],
      if (session.sidecarSubtitles.isNotEmpty) _IosPanelSection('同目录字幕'),
      for (final file in session.sidecarSubtitles)
        _IosPanelRow(
          key: ValueKey('ios-player-sidecar-${file.path}'),
          title: file.displayName,
          subtitle: file.languageHint,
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
        _IosPanelRow(
          key: ValueKey('ios-player-subtitle-external-${track.id}'),
          title: track.displayName,
          subtitle: '外挂字幕',
          selected: track.id == state.subtitleId,
          onTap: () => unawaited(session.selectSubtitle(track.id)),
        ),
      if (state.audio.isEmpty &&
          state.subtitles.isEmpty &&
          session.serverSubtitles.isEmpty &&
          session.loading)
        _IosPanelHint('正在读取字幕…'),
    ];
  }

  List<Widget> _speed(BuildContext context) {
    final rate = session.playbackRate.value;
    return [
      Container(
        key: const ValueKey('ios-player-speed-current'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '当前倍速',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '调整后立即生效',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .58),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              formatIosPlaybackRate(rate),
              key: const ValueKey('ios-player-speed-current-value'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
      const _IosPanelSection('速度预设'),
      for (final preset in iosPlayerPlaybackRatePresets)
        _IosPanelRow(
          key: ValueKey('ios-player-speed-${preset.toString()}'),
          title: formatIosPlaybackRate(preset),
          subtitle: preset == 1.0 ? '正常速度' : null,
          selected: (rate - preset).abs() < .001,
          onTap: () => unawaited(session.rate(preset)),
        ),
    ];
  }

  List<Widget> _quality(BuildContext context) {
    final options = session.qualityOptions;
    if (options.isEmpty) {
      return const [_IosPanelHint('当前片源不支持切换清晰度。')];
    }
    return [
      for (final option in options)
        _IosPanelRow(
          key: ValueKey('ios-player-quality-${option.id}'),
          title: option.label,
          subtitle: option.detail,
          selected: option.id == session.quality.id,
          onTap: () {
            Navigator.of(context).pop();
            unawaited(session.selectQuality(option));
          },
        ),
    ];
  }
}

class _IosPanelRow extends StatelessWidget {
  const _IosPanelRow({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0x26FFFFFF) : const Color(0x0DFFFFFF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? const Color(0x40FFFFFF)
                  : const Color(0x14FFFFFF),
              width: .7,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: selected
                    ? const Icon(
                        CupertinoIcons.checkmark,
                        size: 16,
                        color: Colors.white,
                      )
                    : null,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.22,
                      ),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .62),
                          fontSize: 12,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosPanelSection extends StatelessWidget {
  const _IosPanelSection(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Text(
      title,
      style: TextStyle(
        color: Colors.white.withValues(alpha: .6),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _IosPanelHint extends StatelessWidget {
  const _IosPanelHint(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white.withValues(alpha: .66),
        fontSize: 13,
        height: 1.35,
      ),
    ),
  );
}

class _IosPanelAdjustButton extends StatelessWidget {
  const _IosPanelAdjustButton({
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
      minimumSize: const Size.square(32),
      onPressed: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(9),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 15, color: Colors.white),
      ),
    ),
  );
}

class _IosPlayerStatsPanel extends StatefulWidget {
  const _IosPlayerStatsPanel({required this.session});

  final PlaybackSession session;

  @override
  State<_IosPlayerStatsPanel> createState() => _IosPlayerStatsPanelState();
}

class _IosPlayerStatsPanelState extends State<_IosPlayerStatsPanel> {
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
  Widget build(BuildContext context) =>
      ValueListenableBuilder<VideoPlaybackStats>(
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
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '约每秒采样 · 只读',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .58),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Container(
                        key: const ValueKey('ios-player-stats-state'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x16FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          stateLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-fps'),
                  title: '输出 FPS（估算）',
                  value: _fps(stats),
                ),
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-decoder-drops'),
                  title: '解码器丢帧',
                  value: _count(stats.decoderDroppedFrames),
                ),
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-output-drops'),
                  title: '视频输出丢帧',
                  value: _count(stats.outputDroppedFrames),
                ),
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-hwdec'),
                  title: '实际解码',
                  value: _hardwareDecoder(stats),
                ),
                if (stats.renderPasses.isEmpty)
                  _IosStatRow(
                    key: const ValueKey('ios-player-stats-vo'),
                    title: 'VO 渲染 pass',
                    value: '-- · 当前 VO 未提供统计',
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                    child: Text(
                      'VO 渲染 pass · 仅显示已返回项，非整帧或 GPU 总耗时',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .52),
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                  for (
                    var index = 0;
                    index < stats.renderPasses.length;
                    index++
                  )
                    _IosStatRow(
                      key: ValueKey('ios-player-stats-vo-$index'),
                      title: _safePassName(stats.renderPasses[index].name),
                      value: _renderPass(stats.renderPasses[index]),
                    ),
                ],
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-cache'),
                  title: '前向缓存（估算）',
                  value: _forwardCache(stats),
                ),
                _IosStatRow(
                  key: const ValueKey('ios-player-stats-avsync'),
                  title: 'AV 同步偏差',
                  value: _avSync(stats),
                ),
              ],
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

class _IosStatRow extends StatelessWidget {
  const _IosStatRow({required this.title, required this.value, super.key});

  final String title, value;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0x0FFFFFFF),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .68),
              fontSize: 13,
              height: 1.25,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.25,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}
