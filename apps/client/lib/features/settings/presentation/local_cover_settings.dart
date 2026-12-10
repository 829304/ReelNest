import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/design_tokens.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../application/local_cover_settings_provider.dart';

/// SettingsView.thumbnailSettings without the out-of-scope Photos library row.
class LocalCoverSettingsPanel extends ConsumerStatefulWidget {
  const LocalCoverSettingsPanel({super.key});

  @override
  ConsumerState<LocalCoverSettingsPanel> createState() =>
      _LocalCoverSettingsPanelState();
}

class _LocalCoverSettingsPanelState
    extends ConsumerState<LocalCoverSettingsPanel> {
  LocalCoverSettings? _lastSettings;
  int? _draftCapturePercent;
  bool _saving = false;
  String? _error;

  Future<void> _save(
    String label,
    Future<void> Function(LocalCoverSettingsController controller) action,
  ) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action(ref.read(localCoverSettingsProvider.notifier));
    } catch (_) {
      if (mounted) setState(() => _error = '$label保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setMode(LocalCoverMode mode) async {
    final current = ref.read(localCoverSettingsProvider).value;
    if (current?.mode == mode) return;
    await _save('缺失封面处理', (controller) => controller.setMode(mode));
  }

  Future<void> _setAvoidBlackFrames(bool value) async {
    final current = ref.read(localCoverSettingsProvider).value;
    if (current?.avoidBlackFrames == value) return;
    await _save('避开黑屏设置', (controller) {
      return controller.setAvoidBlackFrames(value);
    });
  }

  Future<void> _setCapturePercent(int value) async {
    final normalized = value.clamp(5, 30);
    final current = ref.read(localCoverSettingsProvider).value;
    if (current?.capturePercent == normalized) {
      if (mounted) setState(() => _draftCapturePercent = null);
      return;
    }
    await _save('截图位置', (controller) {
      return controller.setCapturePercent(normalized);
    });
    if (mounted) setState(() => _draftCapturePercent = null);
  }

  Future<void> _setConcurrency(int value) async {
    final current = ref.read(localCoverSettingsProvider).value;
    if (current?.concurrency == value) return;
    await _save('并发截图任务', (controller) {
      return controller.setConcurrency(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final asyncSettings = ref.watch(localCoverSettingsProvider);
    final liveSettings = asyncSettings.value;
    if (liveSettings != null) _lastSettings = liveSettings;
    final settings = liveSettings ?? _lastSettings;

    return AppSettingsSection(
      key: const ValueKey('settings-section-local-cover'),
      title: '封面与截图',
      subtitle: '设置缺失封面、视频帧截图和并发任务。',
      icon: Icons.photo_library_outlined,
      child: settings == null
          ? _InitialLocalCoverState(
              error: asyncSettings.hasError,
              onRetry: () => ref.invalidate(localCoverSettingsProvider),
            )
          : _LocalCoverControls(
              settings: settings,
              capturePercent: _draftCapturePercent ?? settings.capturePercent,
              saving: _saving || asyncSettings.isLoading,
              error:
                  _error ?? (asyncSettings.hasError ? '封面设置保存失败，请重试。' : null),
              onModeChanged: _setMode,
              onAvoidBlackFramesChanged: _setAvoidBlackFrames,
              onCapturePercentChanged: (value) {
                if (_draftCapturePercent != value) {
                  setState(() => _draftCapturePercent = value);
                }
              },
              onCapturePercentCommitted: _setCapturePercent,
              onConcurrencyChanged: _setConcurrency,
            ),
    );
  }
}

class _InitialLocalCoverState extends StatelessWidget {
  const _InitialLocalCoverState({required this.error, required this.onRetry});

  final bool error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('local-cover-initial-state'),
    height: 344,
    child: error
        ? Center(
            child: AppSettingsNotice(
              message: '封面设置读取失败，请重试。',
              error: true,
              actionLabel: '重新读取',
              onAction: onRetry,
            ),
          )
        : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
  );
}

class _LocalCoverControls extends StatelessWidget {
  const _LocalCoverControls({
    required this.settings,
    required this.capturePercent,
    required this.saving,
    required this.error,
    required this.onModeChanged,
    required this.onAvoidBlackFramesChanged,
    required this.onCapturePercentChanged,
    required this.onCapturePercentCommitted,
    required this.onConcurrencyChanged,
  });

  final LocalCoverSettings settings;
  final int capturePercent;
  final bool saving;
  final String? error;
  final ValueChanged<LocalCoverMode> onModeChanged;
  final ValueChanged<bool> onAvoidBlackFramesChanged;
  final ValueChanged<int> onCapturePercentChanged;
  final ValueChanged<int> onCapturePercentCommitted;
  final ValueChanged<int> onConcurrencyChanged;

  @override
  Widget build(BuildContext context) {
    final usesVideoFrame = settings.mode == LocalCoverMode.videoFrame;
    final generatesCover = settings.mode != LocalCoverMode.none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSettingsRow(
          title: '缺失封面处理',
          icon: Icons.add_photo_alternate_outlined,
          trailing: _ArtworkFallbackModeCapsules(
            value: settings.mode,
            enabled: !saving,
            onChanged: onModeChanged,
          ),
        ),
        const SizedBox(height: 12),
        AppSettingsDescription(text: settings.mode.description),
        const AppSettingsDivider(),
        AppSettingsRow(
          title: '避开黑屏',
          icon: Icons.nights_stay_outlined,
          trailing: _SettingsSwitch(
            key: const ValueKey('local-cover-avoid-black-frames'),
            value: settings.avoidBlackFrames,
            enabled: usesVideoFrame && !saving,
            semanticLabel: '避开黑屏',
            onChanged: onAvoidBlackFramesChanged,
          ),
        ),
        const AppSettingsDivider(),
        AppSettingsRow(
          title: '截图位置',
          icon: Icons.video_settings_outlined,
          trailing: _CapturePercentControl(
            value: capturePercent,
            enabled: usesVideoFrame && !saving,
            onChanged: onCapturePercentChanged,
            onChangeEnd: onCapturePercentCommitted,
          ),
        ),
        const AppSettingsDivider(),
        AppSettingsRow(
          title: '并发截图任务',
          icon: Icons.memory_rounded,
          trailing: AppMenuControl<int>(
            key: const ValueKey('local-cover-concurrency'),
            value: settings.concurrency,
            label: '${settings.concurrency} 个任务',
            values: const [1, 2, 3, 4],
            itemLabel: (value) => '$value 个任务',
            enabled: generatesCover && !saving,
            busy: saving,
            tooltip: '并发截图任务',
            onSelected: onConcurrencyChanged,
          ),
        ),
        const SizedBox(height: 12),
        const AppSettingsDescription(
          text: '这些设置用于后续扫描或重扫；已经生成的封面不会在修改设置后自动替换。',
        ),
        const SizedBox(height: 8),
        AppSettingsFeedbackSlot(
          key: const ValueKey('local-cover-settings-feedback'),
          message: error,
          busyLabel: saving ? '正在保存…' : null,
          error: error != null,
        ),
      ],
    );
  }
}

class _ArtworkFallbackModeCapsules extends StatelessWidget {
  const _ArtworkFallbackModeCapsules({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final LocalCoverMode value;
  final bool enabled;
  final ValueChanged<LocalCoverMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < 350 || textScale > 1.4) {
          return AppMenuControl<LocalCoverMode>(
            key: const ValueKey('local-cover-mode-menu'),
            value: value,
            label: value.title,
            values: LocalCoverMode.values,
            itemLabel: (mode) => mode.title,
            enabled: enabled,
            tooltip: '缺失封面处理',
            onSelected: onChanged,
          );
        }
        return Container(
          key: const ValueKey('local-cover-mode-capsules'),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: palette.control,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: SegmentedButton<LocalCoverMode>(
            segments: [
              for (final mode in LocalCoverMode.values)
                ButtonSegment(value: mode, label: Text(mode.title)),
            ],
            selected: {value},
            showSelectedIcon: false,
            onSelectionChanged: enabled
                ? (selection) => onChanged(selection.single)
                : null,
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              side: const WidgetStatePropertyAll(BorderSide.none),
              textStyle: const WidgetStatePropertyAll(
                TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? palette.activePillText
                    : palette.idlePillText,
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? palette.activePill
                    : Colors.transparent,
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CapturePercentControl extends StatelessWidget {
  const _CapturePercentControl({
    required this.value,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  int _step(double raw) => ((raw / 5).round() * 5).clamp(5, 30);

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return SizedBox(
      width: 260,
      child: Row(
        children: [
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: palette.selectedTint,
                inactiveTrackColor: palette.border,
                thumbColor: palette.selectedTint,
                overlayColor: palette.selectedTint.withValues(alpha: .12),
              ),
              child: Slider(
                key: const ValueKey('local-cover-capture-percent'),
                value: value.toDouble(),
                min: 5,
                max: 30,
                divisions: 5,
                semanticFormatterCallback: (value) => '${_step(value)}%',
                onChanged: enabled ? (value) => onChanged(_step(value)) : null,
                onChangeEnd: enabled
                    ? (value) => onChangeEnd(_step(value))
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text(
              '$value%',
              key: const ValueKey('local-cover-capture-percent-label'),
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: palette.secondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    required this.value,
    required this.enabled,
    required this.semanticLabel,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final bool enabled;
  final String semanticLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : .48,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: enabled ? () => onChanged(!value) : null,
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : DesignTokens.fastMotion,
            width: 44,
            height: 26,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              color: value ? palette.selectedTint : palette.cleanPanelFill,
              border: Border.all(
                color: value
                    ? Colors.white.withValues(alpha: .36)
                    : palette.border,
              ),
            ),
            child: AnimatedAlign(
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              duration: reduceMotion ? Duration.zero : DesignTokens.fastMotion,
              curve: Curves.easeOutCubic,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .16),
                      blurRadius: 4,
                      offset: const Offset(0, 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
