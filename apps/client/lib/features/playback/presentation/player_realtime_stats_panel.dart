import 'package:flutter/material.dart';

import '../../../player/video_playback_stats.dart';
import 'player_visuals.dart';
import 'player_info_fields.dart';

/// Low-frequency, read-only mpv statistics shown inside playback information.
/// The parent owns sampling; this widget only formats the latest snapshot.
class PlayerRealtimeStatsPanel extends StatelessWidget {
  const PlayerRealtimeStatsPanel({
    required this.stats,
    required this.loading,
    required this.buffering,
    required this.playing,
    required this.available,
    required this.palette,
    super.key,
  });

  final VideoPlaybackStats stats;
  final bool loading;
  final bool buffering;
  final bool playing;
  final bool available;
  final PlayerPalette palette;

  Widget _row(String title, IconData icon, String value) =>
      playerInfoRow(palette, title, icon, value);

  @override
  Widget build(BuildContext context) {
    final active = available && !loading && !buffering && playing;
    final accent = palette.lightContent
        ? playerAccent
        : const Color(0xff925311);
    final mint = palette.lightContent
        ? const Color(0xff81dfc0)
        : const Color(0xff147456);
    final stateColor = active
        ? mint
        : loading || buffering
        ? accent
        : palette.secondary;
    return Column(
      key: const ValueKey('player-realtime-stats'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            spacing: 7,
            children: [
              Icon(Icons.circle, size: 8, color: stateColor),
              Expanded(
                child: Text(
                  _stateLabel,
                  key: const ValueKey('player-realtime-stats-state'),
                  style: TextStyle(
                    fontSize: 13,
                    color: stateColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '约每秒更新',
                style: TextStyle(fontSize: 12, color: palette.secondary),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final metrics = [
              _metric(
                '输出帧率 · 估算',
                Icons.speed_rounded,
                _estimatedFps,
                'FPS',
                accent,
              ),
              _metric('音画同步偏差', Icons.graphic_eq_rounded, _avSync, 'ms', mint),
            ];
            if (box.maxWidth <
                320 * MediaQuery.textScalerOf(context).scale(1)) {
              return Column(
                spacing: 10,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: metrics,
              );
            }
            return Row(
              spacing: 10,
              children: [for (final metric in metrics) Expanded(child: metric)],
            );
          },
        ),
        playerInfoGroup(palette, [
          _row('实际解码', Icons.developer_board_outlined, _hardwareDecoder),
          _row(
            '解码器丢帧',
            Icons.memory_rounded,
            _count(stats.decoderDroppedFrames),
          ),
          _row('视频输出丢帧', Icons.tv_outlined, _count(stats.outputDroppedFrames)),
        ]),
        playerInfoGroup(palette, [
          _row('前向缓存（估算）', Icons.layers_outlined, _forwardCache),
          _row('缓存时长（估算）', Icons.timelapse_rounded, _cacheDuration),
        ]),
        _passes(),
      ],
    );
  }

  Widget _metric(
    String label,
    IconData icon,
    String value,
    String unit,
    Color tint,
  ) => Container(
    padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [tint.withValues(alpha: .14), tint.withValues(alpha: .045)],
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: tint.withValues(alpha: .16)),
    ),
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(icon, size: 17, color: tint),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: palette.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                text: value,
                children: [
                  TextSpan(
                    text: '  $unit',
                    style: TextStyle(
                      color: palette.secondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
              style: TextStyle(
                fontFeatures: playerFigures,
                fontSize: 30,
                height: 1.2,
                fontWeight: FontWeight.w600,
                letterSpacing: -.7,
                color: palette.primary,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _passes() {
    final label = TextStyle(color: palette.secondary, fontSize: 12);
    final number = TextStyle(
      color: palette.primary,
      fontSize: 12,
      fontFeatures: playerFigures,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
          child: Row(
            spacing: 7,
            children: [
              Icon(
                Icons.stacked_line_chart_rounded,
                color: palette.secondary,
                size: 16,
              ),
              Expanded(
                child: Text(
                  '渲染耗时',
                  style: TextStyle(
                    color: palette.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text('VO · ms', style: label),
            ],
          ),
        ),
        if (stats.renderPasses.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('-- · 当前 VO 未提供统计', style: label),
          )
        else ...[
          LayoutBuilder(
            builder: (context, box) {
              final compact =
                  box.maxWidth <
                  330 * MediaQuery.textScalerOf(context).scale(1);
              Widget row(
                String name,
                List<String> values, {
                bool heading = false,
              }) {
                final title = Text(name, style: label);
                final times = [
                  for (final value in values)
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: heading ? label : number,
                      ),
                    ),
                ];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            if (!heading) title,
                            Row(children: times),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(flex: 2, child: title),
                            ...times,
                          ],
                        ),
                );
              }

              return playerInfoGroup(palette, [
                row('渲染步骤', ['最近', '平均', '峰值'], heading: true),
                for (final pass in stats.renderPasses)
                  row(_safePassName(pass.name), [
                    _milliseconds(pass.lastMilliseconds),
                    _milliseconds(pass.averageMilliseconds),
                    _milliseconds(pass.peakMilliseconds),
                  ]),
              ]);
            },
          ),
          Text('仅列出视频输出返回的步骤，不代表整帧或 GPU 总耗时。', style: label),
        ],
      ],
    );
  }

  String get _stateLabel {
    if (loading) return '正在载入';
    if (!available) return '暂不可用';
    if (buffering) return '正在缓冲';
    return playing ? '播放中' : '已暂停';
  }

  String get _estimatedFps {
    final value = stats.estimatedFps;
    if (value == null || !value.isFinite || value < 0) return '--';
    return value.toStringAsFixed(2);
  }

  String _count(int? value) => value == null || value < 0 ? '--' : '$value';

  String get _hardwareDecoder {
    final value = stats.hardwareDecoder?.trim();
    if (value == null || value.isEmpty) return '--';
    if (value.toLowerCase() == 'no') return '软件解码';
    if (_looksLikeLocation(value)) return '--';
    return _singleLine(value, maximum: 48);
  }

  String get _forwardCache {
    final bytes = stats.forwardCacheBytes;
    return bytes == null || bytes < 0 ? '--' : formatPlayerBytes(bytes);
  }

  String get _cacheDuration {
    final seconds = stats.forwardCacheSeconds;
    return seconds == null || !seconds.isFinite || seconds < 0
        ? '--'
        : '${seconds.toStringAsFixed(1)} s';
  }

  String get _avSync {
    final seconds = stats.avSyncSeconds;
    if (seconds == null || !seconds.isFinite) return '--';
    final milliseconds = seconds * 1000;
    final prefix = milliseconds > 0 ? '+' : '';
    return '$prefix${milliseconds.toStringAsFixed(1)}';
  }

  String _milliseconds(double? value) {
    if (value == null || !value.isFinite || value < 0) return '--';
    final digits = value < 10 ? 3 : 2;
    return value.toStringAsFixed(digits);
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
}
