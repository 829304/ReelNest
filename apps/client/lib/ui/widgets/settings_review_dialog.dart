import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/source_sheet_palette.dart';
import 'app_feedback.dart';
import 'app_sheet.dart';
import 'settings_surfaces.dart';
import 'source_sheet_button.dart';

class SettingsReviewRow extends StatelessWidget {
  const SettingsReviewRow({
    required this.title,
    required this.icon,
    required this.buttonIcon,
    required this.buttonKey,
    required this.countLabel,
    required this.failed,
    required this.onRetry,
    required this.dialogBuilder,
    super.key,
  });

  final String title;
  final IconData icon, buttonIcon;
  final Key buttonKey;
  final String? countLabel;
  final bool failed;
  final VoidCallback onRetry;
  final WidgetBuilder? dialogBuilder;

  @override
  Widget build(BuildContext context) => AppSettingsRow(
    title: title,
    icon: icon,
    trailing: Wrap(
      spacing: 10,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          countLabel ?? (failed ? '读取失败' : '正在读取…'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SourceSheetButton(
          key: buttonKey,
          label: failed ? '重试' : '查看',
          icon: Icon(buttonIcon, size: 17),
          onPressed: failed
              ? onRetry
              : dialogBuilder == null
              ? null
              : () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: dialogBuilder!,
                ),
        ),
      ],
    ),
  );
}

class SettingsReviewDialog<T> extends StatelessWidget {
  const SettingsReviewDialog({
    required this.title,
    required this.subtitle,
    required this.note,
    required this.icon,
    required this.width,
    required this.busy,
    required this.operationError,
    required this.loadError,
    required this.onRetry,
    required this.result,
    required this.buildContent,
    super.key,
  });

  final String title, subtitle, note, loadError;
  final String? operationError;
  final IconData icon;
  final double width;
  final bool busy;
  final VoidCallback onRetry;
  final AsyncValue<T> result;
  final Widget Function(T) buildContent;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: palette.page,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.border),
        ),
        child: SizedBox(
          width: width,
          height: 660,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetHeader(
                  title: title,
                  subtitle: subtitle,
                  icon: Icon(icon, size: 30, color: palette.selectedTint),
                ),
                AppInfoNote(
                  text: note,
                  icon: const Icon(Icons.info_outline, size: 14),
                  surface: palette.staticSurface,
                  border: palette.border,
                  iconTint: palette.selectedTint,
                  textColor: palette.secondary,
                ),
                const SizedBox(height: 12),
                if (operationError case final error?) ...[
                  AppInlineNotice(message: error, kind: AppFeedbackKind.error),
                  const SizedBox(height: 10),
                ],
                Expanded(
                  child: result.when(
                    skipLoadingOnReload: false,
                    skipLoadingOnRefresh: false,
                    loading: () => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    error: (_, _) => Center(
                      child: AppSettingsNotice(
                        message: loadError,
                        error: true,
                        actionLabel: '重试',
                        onAction: onRetry,
                      ),
                    ),
                    data: buildContent,
                  ),
                ),
                const SizedBox(height: 12),
                AppSheetActionFooter(
                  panelBorder: palette.panelBorder,
                  solarLightTint: palette.solar,
                  actions: [
                    SourceSheetButton(
                      label: '完成',
                      icon: const Icon(Icons.check_rounded, size: 16),
                      prominent: true,
                      onPressed: busy ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
