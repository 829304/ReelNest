import 'dart:async';

import 'package:flutter/material.dart';

import '../../../ui/widgets/slider_overlay_scope.dart';
import '../application/playback_session.dart';
import '../domain/playback_marker.dart';
import '../domain/playback_options.dart';
import '../domain/video_queue.dart';
import '../domain/video_equalizer_settings.dart';
import '../domain/video_scrubber_preview_mode.dart';
import '../domain/video_screenshot.dart';
import 'player_visuals.dart';
import 'player_setting_controls.dart';

/// PlayerView's playback behavior rows. Advanced tabs remain separate work.
class PlayerBasicSettings extends StatelessWidget {
  const PlayerBasicSettings({
    required this.session,
    required this.palette,
    this.showControlError = true,
    super.key,
  });
  final PlaybackSession session;
  final PlayerPalette palette;
  final bool showControlError;

  void change(PlaybackOptions Function(PlaybackOptions) update) =>
      unawaited(session.changeOptions(update));

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.precision]),
    builder: (context, _) {
      final value = session.options;
      final precision = session.precision.value;
      final equalizer = session.equalizerSettings;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          sectionTitle('播放行为'),
          row(
            '默认倍速',
            Icons.speed,
            choices<double>(
              [.75, 1, 1.25, 1.5, 2],
              value.defaultRate,
              (v) =>
                  '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}x',
              (v) => change((o) => o.copyWith(defaultRate: v)),
            ),
          ),
          row(
            '快进/快退',
            Icons.fast_forward,
            choices<double>(
              [5, 10, 15, 30],
              value.skipSeconds,
              (v) => '${v.toInt()}秒',
              (v) => change((o) => o.copyWith(skipSeconds: v)),
            ),
          ),
          row(
            '恢复回退',
            Icons.replay,
            choices<double>(
              [0, 5, 10, 15, 30],
              value.rewindSeconds,
              (v) => v == 0 ? '关闭' : '${v.toInt()}秒',
              (v) => change((o) => o.copyWith(rewindSeconds: v)),
            ),
          ),
          row(
            '片头片尾',
            Icons.skip_next_rounded,
            choices<VideoMarkerSkipBehavior>(
              VideoMarkerSkipBehavior.values,
              precision.skipBehavior,
              (behavior) => behavior.title,
              (behavior) => unawaited(session.setMarkerSkipBehavior(behavior)),
              keyFor: (behavior) => ValueKey('marker-skip-${behavior.name}'),
            ),
          ),
          row(
            '记忆进度',
            Icons.history,
            toggle(
              value.rememberPosition,
              (v) => change((o) => o.copyWith(rememberPosition: v)),
            ),
          ),
          row(
            '记忆本片倍速',
            Icons.speed,
            toggle(
              value.rememberRate,
              (v) => change((o) => o.copyWith(rememberRate: v)),
            ),
          ),
          row(
            '启动音量',
            Icons.volume_up,
            toggle(
              value.useLaunchVolume,
              (v) => change((o) => o.copyWith(useLaunchVolume: v)),
            ),
          ),
          if (value.useLaunchVolume)
            row(
              '音量设定',
              Icons.volume_up,
              Row(
                children: [
                  Expanded(
                    child: SliderOverlayScope(
                      child: Slider(
                        value: value.launchVolume,
                        min: 0,
                        max: 100,
                        label: '${value.launchVolume.round()}%',
                        onChanged: (v) =>
                            change((o) => o.copyWith(launchVolume: v)),
                      ),
                    ),
                  ),
                  Text(
                    '${value.launchVolume.round()}%',
                    style: TextStyle(fontSize: 11, color: palette.secondary),
                  ),
                ],
              ),
            ),
          row(
            '播放结束',
            Icons.skip_next,
            choices<VideoEndAction>(
              VideoEndAction.values,
              session.endAction,
              (a) => a.label,
              (a) => unawaited(session.setEndAction(a)),
              keyFor: (a) => ValueKey('end-action-${a.name}'),
            ),
          ),
          row(
            '自动标记已看',
            Icons.check_circle_outline,
            toggle(
              value.autoMarkWatched,
              (v) => change((o) => o.copyWith(autoMarkWatched: v)),
            ),
          ),
          row(
            '变调保护',
            Icons.music_note,
            toggle(
              value.pitchCorrection,
              (v) => change((o) => o.copyWith(pitchCorrection: v)),
            ),
          ),
          sectionTitle('音频均衡器', separated: true),
          row(
            '启用均衡器',
            Icons.tune_rounded,
            toggle(
              equalizer.enabled,
              (enabled) =>
                  unawaited(session.updateEqualizerSettings(enabled: enabled)),
              key: const ValueKey('video-equalizer-enabled'),
            ),
          ),
          if (equalizer.enabled)
            row(
              '预设',
              Icons.graphic_eq_rounded,
              choices<VideoEqualizerPreset>(
                VideoEqualizerPreset.values,
                equalizer.preset,
                (preset) => preset.displayName,
                (preset) =>
                    unawaited(session.updateEqualizerSettings(preset: preset)),
                wrap: true,
                keyFor: (preset) =>
                    ValueKey('video-equalizer-preset-${preset.name}'),
              ),
            ),
          sectionTitle('窗口与时间轴', separated: true),
          row(
            '窗口置顶',
            Icons.push_pin_outlined,
            toggle(
              value.alwaysOnTop,
              (v) => change((o) => o.copyWith(alwaysOnTop: v)),
            ),
          ),
          row(
            '预览图',
            Icons.preview_outlined,
            choices<VideoScrubberPreviewMode>(
              VideoScrubberPreviewMode.values,
              value.videoScrubberPreviewMode,
              (mode) => mode.label,
              (mode) => change(
                (options) => options.copyWith(videoScrubberPreviewMode: mode),
              ),
              keyFor: (mode) => ValueKey('scrubber-preview-${mode.name}'),
            ),
          ),
          row(
            '截图内容',
            Icons.camera_alt_outlined,
            choices<VideoScreenshotMode>(
              VideoScreenshotMode.values,
              session.screenshotMode,
              (mode) => mode.label,
              (mode) => unawaited(session.setScreenshotMode(mode)),
              keyFor: (mode) => ValueKey('screenshot-mode-${mode.name}'),
            ),
          ),
          row(
            '剩余时间',
            Icons.timer_outlined,
            toggle(
              value.showRemainingTime,
              (v) => change((o) => o.copyWith(showRemainingTime: v)),
            ),
          ),
          if (showControlError && session.controlError != null)
            PlayerInlineNotice(
              message: session.controlError!,
              palette: palette,
            ),
        ],
      );
    },
  );

  Widget sectionTitle(String title, {bool separated = false}) => Padding(
    padding: EdgeInsets.only(top: separated ? 7 : 0),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: palette.primary,
      ),
    ),
  );

  Widget row(String title, IconData icon, Widget control) =>
      PlayerSettingControls(palette).row(title, icon, control);

  Widget choices<T>(
    List<T> items,
    T selected,
    String Function(T) label,
    ValueChanged<T> onSelect, {
    Key Function(T)? keyFor,
    bool wrap = false,
  }) => PlayerSettingControls(palette)
      .choices(items, selected, label, onSelect, keyFor: keyFor, wrap: wrap);

  Widget toggle(bool value, ValueChanged<bool> onChanged, {Key? key}) => Align(
    alignment: Alignment.centerRight,
    child: Semantics(
      key: key,
      toggled: value,
      label: value ? '开启' : '关闭',
      child: playerSwitch(palette, value, onChanged),
    ),
  );
}

/// PlayerInlineSpeedControl: live .5–3x adjustment, remember only on release.
class PlayerSpeedControl extends StatefulWidget {
  const PlayerSpeedControl({
    required this.session,
    required this.palette,
    super.key,
  });
  final PlaybackSession session;
  final PlayerPalette palette;
  @override
  State<PlayerSpeedControl> createState() => _PlayerSpeedControlState();
}

class _PlayerSpeedControlState extends State<PlayerSpeedControl> {
  double? _drag;
  static const stops = [.5, .75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];
  double snap(double value) {
    final nearest = stops.reduce(
      (a, b) => (a - value).abs() < (b - value).abs() ? a : b,
    );
    return (nearest - value).abs() < .045 ? nearest : value;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: widget.session.playbackRate,
    builder: (context, rate, _) {
      final value = (_drag ?? rate).clamp(.5, 3.0);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              spacing: 9,
              children: [
                Expanded(
                  child: SliderOverlayScope(
                    child: Slider(
                      value: value,
                      semanticFormatterCallback: (v) =>
                          '播放倍速 ${formatPlayerRate(snap(v))}',
                      min: .5,
                      max: 3,
                      onChangeStart: (v) => setState(() => _drag = v),
                      onChanged: (v) {
                        final speed = snap(v);
                        setState(() => _drag = speed);
                        unawaited(widget.session.rate(speed, remember: false));
                      },
                      onChangeEnd: (v) async {
                        await widget.session.rate(snap(v));
                        if (mounted) setState(() => _drag = null);
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${value.toStringAsFixed(2)}×',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: widget.palette.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 67),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final tick in const [.5, 1.0, 1.5, 2.0, 2.5, 3.0])
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$tick×',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: (value - tick).abs() < .001
                              ? widget.palette.accent
                              : widget.palette.secondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
