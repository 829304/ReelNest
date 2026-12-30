import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import '../theme/source_sheet_palette.dart';
import 'app_dialog_frame.dart';
import 'source_sheet_button.dart';

class AppConfirmationDialog extends StatelessWidget {
  const AppConfirmationDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.subtitle,
    this.leading,
    this.destructive = false,
    this.cancelLabel = '取消',
    super.key,
  });

  final String title;
  final String? subtitle;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final Widget? leading;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = SourceSheetPalette.of(context);
    final tint = destructive ? theme.colorScheme.error : palette.selectedTint;
    final icon =
        leading ??
        Icon(
          destructive
              ? Icons.warning_amber_rounded
              : Icons.help_outline_rounded,
          size: 23,
          color: tint,
        );
    return AppDialogFrame(
      frameKey: const ValueKey('app-confirmation-dialog'),
      maxHeight: 520,
      title: title,
      subtitle: subtitle,
      leading: icon,
      tint: tint,
      content: Text(
        message,
        style: TextStyle(
          fontSize: DesignTokens.callout,
          height: 1.5,
          color: palette.secondary,
        ),
      ),
      actions: [
        SourceSheetButton(
          key: const ValueKey('app-confirmation-cancel'),
          label: cancelLabel,
          outlined: true,
          autofocus: true,
          height: 36,
          horizontalPadding: 15,
          onPressed: () => Navigator.pop(context, false),
        ),
        SourceSheetButton(
          key: const ValueKey('app-confirmation-confirm'),
          label: confirmLabel,
          danger: destructive,
          prominent: true,
          height: 36,
          horizontalPadding: 15,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
  }
}
