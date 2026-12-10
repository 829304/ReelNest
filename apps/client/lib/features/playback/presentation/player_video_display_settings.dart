import 'dart:async';

import 'package:flutter/material.dart';

import '../application/playback_session.dart';
import '../domain/video_color_adjustments.dart';
import '../domain/video_denoise_mode.dart';
import '../domain/video_display_settings.dart';
import '../domain/video_performance_settings.dart';
import '../domain/video_render_settings.dart';
import '../domain/video_sharpen_mode.dart';
import 'player_setting_controls.dart';
import 'player_visuals.dart';

/// PlayerView.swift's "画面显示" and "画面调整" settings groups.
///
/// These controls expose the original aspect, crop, deinterlace, rotation,
/// mirror, five color adjustments, sharpening, denoising, buffering, hardware
/// decode, debanding and HDR tone mapping.
class PlayerVideoDisplaySettings extends StatelessWidget {
  const PlayerVideoDisplaySettings({
    required this.session,
    required this.palette,
    this.showControlError = true,
    super.key,
  });

  final PlaybackSession session;
  final PlayerPalette palette;
  final bool showControlError;

  PlayerSettingControls get _controls => PlayerSettingControls(palette);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) {
      final value = session.displaySettings;
      return Column(
        key: const ValueKey('player-video-display-settings'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            '画面显示',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: palette.subdued,
            ),
          ),
          _controls.row(
            '画面比例',
            Icons.aspect_ratio_rounded,
            _controls.choices<VideoAspectOverride>(
              VideoAspectOverride.values,
              value.aspectOverride,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateDisplaySettings(
                  (current) => current.copyWith(aspectOverride: item),
                ),
              ),
              keyFor: (item) => ValueKey('video-aspect-${item.name}'),
            ),
          ),
          _controls.row(
            '黑边裁切',
            Icons.crop_rounded,
            _controls.choices<VideoCropMode>(
              VideoCropMode.values,
              value.cropMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateDisplaySettings(
                  (current) => current.copyWith(cropMode: item),
                ),
              ),
              keyFor: (item) => ValueKey('video-crop-${item.name}'),
            ),
          ),
          _controls.row(
            '去隔行',
            Icons.dehaze_rounded,
            _controls.choices<VideoDeinterlaceMode>(
              VideoDeinterlaceMode.values,
              value.deinterlaceMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateDisplaySettings(
                  (current) => current.copyWith(deinterlaceMode: item),
                ),
              ),
              keyFor: (item) => ValueKey('video-deinterlace-${item.name}'),
            ),
          ),
          _controls.row(
            '画面旋转',
            Icons.rotate_right_rounded,
            _controls.choices<VideoRotationMode>(
              VideoRotationMode.values,
              value.rotationMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateDisplaySettings(
                  (current) => current.copyWith(rotationMode: item),
                ),
              ),
              keyFor: (item) => ValueKey('video-rotation-${item.name}'),
            ),
          ),
          _controls.row(
            '镜像翻转',
            Icons.compare_arrows_rounded,
            _controls.choices<VideoFlipMode>(
              VideoFlipMode.values,
              value.flipMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateDisplaySettings(
                  (current) => current.copyWith(flipMode: item),
                ),
              ),
              keyFor: (item) => ValueKey('video-flip-${item.name}'),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '画面调整',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: palette.subdued,
            ),
          ),
          _colorRow(
            '亮度',
            Icons.wb_sunny_outlined,
            'brightness',
            value: session.colorAdjustments.brightness,
            read: (current) => current.brightness,
            update: (current, next) => current.copyWith(brightness: next),
          ),
          _colorRow(
            '对比度',
            Icons.contrast_rounded,
            'contrast',
            value: session.colorAdjustments.contrast,
            read: (current) => current.contrast,
            update: (current, next) => current.copyWith(contrast: next),
          ),
          _colorRow(
            '饱和度',
            Icons.water_drop_outlined,
            'saturation',
            value: session.colorAdjustments.saturation,
            read: (current) => current.saturation,
            update: (current, next) => current.copyWith(saturation: next),
          ),
          _colorRow(
            '伽马',
            Icons.auto_fix_high_rounded,
            'gamma',
            value: session.colorAdjustments.gamma,
            read: (current) => current.gamma,
            update: (current, next) => current.copyWith(gamma: next),
          ),
          _colorRow(
            '色相',
            Icons.palette_outlined,
            'hue',
            value: session.colorAdjustments.hue,
            read: (current) => current.hue,
            update: (current, next) => current.copyWith(hue: next),
          ),
          _controls.row(
            '锐化',
            Icons.change_history_rounded,
            _controls.choices<VideoSharpenMode>(
              VideoSharpenMode.values,
              session.sharpenMode,
              (item) => item.displayName,
              (item) => unawaited(session.setSharpenMode(item)),
              keyFor: (item) => ValueKey('video-sharpen-${item.name}'),
            ),
          ),
          _controls.row(
            '降噪',
            Icons.waves_rounded,
            _controls.choices<VideoDenoiseMode>(
              VideoDenoiseMode.values,
              session.denoiseMode,
              (item) => item.displayName,
              (item) => unawaited(session.setDenoiseMode(item)),
              keyFor: (item) => ValueKey('video-denoise-${item.name}'),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '播放性能',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: palette.subdued,
            ),
          ),
          _controls.row(
            '弱网内存缓冲',
            Icons.memory_rounded,
            PlayerSettingToggle(
              toggleKey: const ValueKey('video-memory-buffering-toggle'),
              value: session.performanceSettings.memoryBufferingEnabled,
              palette: palette,
              onChanged: (enabled) => unawaited(
                session.updatePerformanceSettings(
                  memoryBufferingEnabled: enabled,
                ),
              ),
            ),
          ),
          _controls.row(
            '硬件解码',
            Icons.developer_board_rounded,
            _controls.choices<VideoHardwareDecodingMode>(
              VideoHardwareDecodingMode.values,
              session.performanceSettings.hardwareDecodingMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updatePerformanceSettings(hardwareDecodingMode: item),
              ),
              keyFor: (item) =>
                  ValueKey('video-hardware-decoding-${item.name}'),
            ),
          ),
          _controls.row(
            '去色带',
            Icons.auto_awesome_rounded,
            _controls.choices<VideoDebandMode>(
              VideoDebandMode.values,
              session.renderSettings.debandMode,
              (item) => item.displayName,
              (item) =>
                  unawaited(session.updateRenderSettings(debandMode: item)),
              keyFor: (item) => ValueKey('video-deband-${item.name}'),
            ),
          ),
          _controls.row(
            'HDR 映射',
            Icons.hdr_on_rounded,
            _controls.choices<VideoToneMappingMode>(
              VideoToneMappingMode.values,
              session.renderSettings.toneMappingMode,
              (item) => item.displayName,
              (item) => unawaited(
                session.updateRenderSettings(toneMappingMode: item),
              ),
              keyFor: (item) => ValueKey('video-tone-mapping-${item.name}'),
            ),
          ),
          if (showControlError && session.controlError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: PlayerInlineNotice(
                message: session.controlError!,
                palette: palette,
              ),
            ),
        ],
      );
    },
  );

  Widget _colorRow(
    String title,
    IconData icon,
    String keyPrefix, {
    required double value,
    required double Function(VideoColorAdjustments current) read,
    required VideoColorAdjustments Function(
      VideoColorAdjustments current,
      double next,
    )
    update,
  }) => _controls.row(
    title,
    icon,
    _ColorAdjustmentControls(
      value: _colorValueText(value),
      keyPrefix: 'video-color-$keyPrefix',
      palette: palette,
      onDecrease: () => unawaited(
        session.updateColorAdjustments(
          (current) => update(current, read(current) - 5),
        ),
      ),
      onReset: () => unawaited(
        session.updateColorAdjustments((current) => update(current, 0)),
      ),
      onIncrease: () => unawaited(
        session.updateColorAdjustments(
          (current) => update(current, read(current) + 5),
        ),
      ),
    ),
  );

  String _colorValueText(double value) {
    final rounded = value.round();
    return rounded == 0 ? '0' : '${rounded > 0 ? '+' : ''}$rounded';
  }
}

class _ColorAdjustmentControls extends StatelessWidget {
  const _ColorAdjustmentControls({
    required this.value,
    required this.keyPrefix,
    required this.palette,
    required this.onDecrease,
    required this.onReset,
    required this.onIncrease,
  });

  final String value;
  final String keyPrefix;
  final PlayerPalette palette;
  final VoidCallback onDecrease;
  final VoidCallback onReset;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      _ColorAdjustmentButton(
        key: ValueKey('$keyPrefix-decrease'),
        tooltip: '减少',
        icon: Icons.remove_rounded,
        palette: palette,
        onPressed: onDecrease,
      ),
      Container(
        key: ValueKey('$keyPrefix-value'),
        width: 76,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.choiceFill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.rowStroke, width: .8),
        ),
        child: Text(
          value,
          maxLines: 1,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: palette.primary,
          ),
        ),
      ),
      _ColorAdjustmentButton(
        key: ValueKey('$keyPrefix-reset'),
        tooltip: '恢复默认',
        icon: Icons.refresh_rounded,
        palette: palette,
        onPressed: onReset,
      ),
      _ColorAdjustmentButton(
        key: ValueKey('$keyPrefix-increase'),
        tooltip: '增加',
        icon: Icons.add_rounded,
        palette: palette,
        onPressed: onIncrease,
      ),
    ],
  );
}

class _ColorAdjustmentButton extends StatelessWidget {
  const _ColorAdjustmentButton({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final PlayerPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: SizedBox(
      width: 28,
      height: 26,
      child: PlayerMenuRowSurface(
        palette: palette,
        radius: 8,
        minHeight: 26,
        padding: EdgeInsets.zero,
        fill: palette.choiceFill,
        stroke: palette.rowStroke,
        onTap: onPressed,
        child: Center(child: Icon(icon, size: 13, color: palette.secondary)),
      ),
    ),
  );
}
