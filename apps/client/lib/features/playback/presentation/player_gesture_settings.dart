import 'dart:async';

import 'package:flutter/material.dart';

import '../application/playback_session.dart';
import '../domain/video_gesture_settings.dart';
import 'player_setting_controls.dart';
import 'player_visuals.dart';

class PlayerGestureSettings extends StatelessWidget {
  const PlayerGestureSettings({
    required this.session,
    required this.palette,
    super.key,
  });

  final PlaybackSession session;
  final PlayerPalette palette;

  void _change(VideoGestureSettings Function(VideoGestureSettings) update) {
    unawaited(
      session.changeOptions(
        (options) => options.copyWith(gestures: update(options.gestures)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) {
      final settings = session.options.gestures;
      final controls = PlayerSettingControls(palette);

      Widget toggle(
        String title,
        IconData icon,
        String id,
        bool value,
        VideoGestureSettings Function(VideoGestureSettings, bool) update,
      ) => controls.row(
        title,
        icon,
        PlayerSettingToggle(
          toggleKey: ValueKey('player-gesture-$id'),
          label: title,
          value: value,
          palette: palette,
          onChanged: (enabled) =>
              _change((current) => update(current, enabled)),
        ),
      );

      return Column(
        key: const ValueKey('player-gesture-settings'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 15,
        children: [
          _group('鼠标操作', [
            toggle(
              '双击全屏',
              Icons.open_in_full_rounded,
              'double-click-fullscreen',
              settings.doubleClickFullscreen,
              (current, enabled) =>
                  current.copyWith(doubleClickFullscreen: enabled),
            ),
            toggle(
              '滚轮音量',
              Icons.mouse_outlined,
              'wheel-volume',
              settings.mouseWheelVolumeEnabled,
              (current, enabled) =>
                  current.copyWith(mouseWheelVolumeEnabled: enabled),
            ),
          ]),
          _group('触控板手势', [
            toggle(
              '启用手势',
              Icons.gesture_rounded,
              'trackpad-enabled',
              settings.trackpadGesturesEnabled,
              (current, enabled) =>
                  current.copyWith(trackpadGesturesEnabled: enabled),
            ),
            toggle(
              '横扫跳转',
              Icons.swap_horiz_rounded,
              'horizontal-seek',
              settings.trackpadHorizontalSeekEnabled,
              (current, enabled) =>
                  current.copyWith(trackpadHorizontalSeekEnabled: enabled),
            ),
            toggle(
              '竖扫音量',
              Icons.volume_up_outlined,
              'vertical-volume',
              settings.trackpadVerticalVolumeEnabled,
              (current, enabled) =>
                  current.copyWith(trackpadVerticalVolumeEnabled: enabled),
            ),
            toggle(
              '捏合全屏',
              Icons.open_in_full_rounded,
              'pinch-fullscreen',
              settings.trackpadPinchFullscreenEnabled,
              (current, enabled) =>
                  current.copyWith(trackpadPinchFullscreenEnabled: enabled),
            ),
            controls.row(
              '灵敏度',
              Icons.speed_rounded,
              controls.choices(
                VideoTrackpadGestureSensitivity.values,
                settings.sensitivity,
                (item) => item.displayName,
                (item) =>
                    _change((current) => current.copyWith(sensitivity: item)),
                keyFor: (item) =>
                    ValueKey('player-gesture-sensitivity-${item.name}'),
              ),
            ),
          ]),
        ],
      );
    },
  );

  Widget _group(String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: palette.subdued,
        ),
      ),
      ...rows,
    ],
  );
}
