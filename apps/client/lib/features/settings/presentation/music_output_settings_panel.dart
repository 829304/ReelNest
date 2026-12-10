import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_policy_switch.dart';
import '../../music/application/music_output_settings_provider.dart';
import '../../music/domain/music_output_settings.dart';

class MusicOutputSettingsPanel extends ConsumerStatefulWidget {
  const MusicOutputSettingsPanel({super.key});

  @override
  ConsumerState<MusicOutputSettingsPanel> createState() =>
      _MusicOutputSettingsPanelState();
}

class _MusicOutputSettingsPanelState
    extends ConsumerState<MusicOutputSettingsPanel> {
  final _fadeFocus = FocusNode(debugLabel: 'music-fade-duration');
  bool _saving = false;
  bool _savingFade = false;
  Future<void> Function()? _retrySave;
  double? _fadePreview;
  double? _queuedFade;

  @override
  void dispose() {
    _fadeFocus.dispose();
    super.dispose();
  }

  Future<void> _persist(Future<void> Function() save) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _retrySave = null;
    });
    try {
      await save();
    } catch (_) {
      if (mounted) _retrySave = save;
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _fadePreview = null;
        });
      }
    }
  }

  Future<void> _saveFade(double value) async {
    if (_savingFade) {
      _queuedFade = value;
      return;
    }
    if (_saving) return;
    _savingFade = true;
    var target = value;
    await _persist(() async {
      final controller = ref.read(musicOutputSettingsProvider.notifier);
      try {
        while (mounted) {
          await controller.updateSettings(fadeDuration: target);
          final queued = _queuedFade;
          _queuedFade = null;
          if (queued == null || queued == target) break;
          target = queued;
        }
      } catch (_) {
        target = _queuedFade ?? target;
        rethrow;
      }
    });
    _savingFade = false;
    _queuedFade = null;
  }

  @override
  Widget build(BuildContext context) {
    final stored = ref.watch(musicOutputSettingsProvider);
    final settings = stored.value ?? const MusicOutputSettings();
    final enabled = stored.hasValue && !stored.isLoading && !_saving;
    final fadeEditable = enabled || _savingFade;
    final normalization = settings.normalization;
    final transition = settings.transition;
    final fade = _fadePreview ?? settings.fadeDuration;
    final eqEnabled = settings.equalizerEnabled;
    final preset = settings.equalizerPreset;
    final retry = _retrySave;
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final showLoadError =
        !stored.hasValue && stored.hasError && !stored.isLoading;
    return AppSettingsSection(
      key: const ValueKey('settings-section-music-output'),
      title: '音乐播放',
      subtitle: '设置响度均衡、跨曲过渡和均衡器。',
      icon: Icons.music_note_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsRow(
            title: '音乐响度均衡',
            icon: Icons.graphic_eq_rounded,
            trailing: AppMenuControl<MusicLoudnessNormalization>(
              key: const ValueKey('music-normalization'),
              value: normalization,
              label: normalization.displayName,
              tooltip: '音乐响度均衡',
              values: MusicLoudnessNormalization.values,
              itemLabel: (mode) => mode.displayName,
              enabled: enabled,
              onSelected: (mode) {
                if (mode == normalization) return;
                _persist(
                  () => ref
                      .read(musicOutputSettingsProvider.notifier)
                      .updateSettings(normalization: mode),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          const AppSettingsDescription(
            text: '按歌曲已有的 ReplayGain / R128 标签均衡音量，并保留峰值保护。不会修改音乐文件。',
          ),
          const AppSettingsDivider(),
          AppSettingsRow(
            title: '跨曲过渡',
            icon: Icons.arrow_forward_rounded,
            trailing: AppMenuControl<MusicTransitionMode>(
              key: const ValueKey('music-transition'),
              value: transition,
              label: transition.displayName,
              tooltip: '跨曲过渡',
              values: MusicTransitionMode.values,
              itemLabel: (mode) => mode.displayName,
              enabled: enabled,
              onSelected: (mode) {
                if (mode == transition) return;
                _persist(
                  () => ref
                      .read(musicOutputSettingsProvider.notifier)
                      .updateSettings(transition: mode),
                );
              },
            ),
          ),
          if (transition == MusicTransitionMode.softFade) ...[
            const SizedBox(height: 12),
            AppSettingsRow(
              title: '淡入时长',
              icon: Icons.show_chart_rounded,
              trailing: SizedBox(
                width: 250,
                child: Row(
                  children: [
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          activeTrackColor: palette.selectedTint,
                          inactiveTrackColor: palette.border,
                          thumbColor: palette.selectedTint,
                        ),
                        child: Semantics(
                          label: '淡入时长',
                          child: Slider(
                            key: const ValueKey('music-fade-duration'),
                            focusNode: _fadeFocus,
                            value: fade.clamp(.3, 2.0).toDouble(),
                            min: .3,
                            max: 2,
                            divisions: 17,
                            semanticFormatterCallback: _seconds,
                            onChangeStart: fadeEditable
                                ? (_) => _fadeFocus.requestFocus()
                                : null,
                            onChanged: fadeEditable
                                ? (value) =>
                                      setState(() => _fadePreview = value)
                                : null,
                            onChangeEnd: fadeEditable ? _saveFade : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _seconds(fade),
                      style: TextStyle(color: palette.secondary),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const AppSettingsDivider(),
          AppSettingsRow(
            title: '均衡器',
            icon: Icons.tune_rounded,
            trailing: SourcePolicySwitch(
              key: const ValueKey('music-equalizer-toggle'),
              label: eqEnabled ? '已开启' : '已关闭',
              value: eqEnabled,
              onChanged: enabled
                  ? (value) => _persist(
                      () => ref
                          .read(musicOutputSettingsProvider.notifier)
                          .updateSettings(equalizerEnabled: value),
                    )
                  : null,
            ),
          ),
          if (eqEnabled) ...[
            const SizedBox(height: 12),
            AppSettingsRow(
              title: '均衡器预设',
              icon: Icons.toll_rounded,
              trailing: AppMenuControl<MusicEqualizerPreset>(
                key: const ValueKey('music-equalizer-preset'),
                value: preset,
                label: preset.displayName,
                tooltip: '均衡器预设',
                values: MusicEqualizerPreset.values,
                itemLabel: (value) => value.displayName,
                enabled: enabled,
                onSelected: (value) {
                  if (value == preset) return;
                  _persist(
                    () => ref
                        .read(musicOutputSettingsProvider.notifier)
                        .updateSettings(equalizerPreset: value),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            const AppSettingsDescription(
              text: '从低音到高音五段调节，对所有音乐生效；新的设置从下一首开始。',
            ),
          ],
          const SizedBox(height: 8),
          AppSettingsFeedbackSlot(
            message: retry != null
                ? '音乐播放设置保存失败。'
                : showLoadError
                ? '音乐播放设置读取失败。'
                : null,
            error: retry != null || showLoadError,
            busyLabel: _saving
                ? '正在保存…'
                : stored.isLoading
                ? '读取中…'
                : null,
            actionLabel: retry != null || showLoadError ? '重试' : null,
            onAction: retry != null
                ? () => _persist(retry)
                : showLoadError
                ? () => ref.invalidate(musicOutputSettingsProvider)
                : null,
          ),
        ],
      ),
    );
  }
}

String _seconds(double value) => '${value.toStringAsFixed(1)} 秒';
