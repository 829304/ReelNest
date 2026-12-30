import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import '../theme/source_sheet_palette.dart';

/// The caller owns dismissal, validation, busy state and the safe default action.
class AppDialogFrame extends StatelessWidget {
  const AppDialogFrame({
    required this.frameKey,
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.tint,
    required this.content,
    required this.actions,
    required this.maxHeight,
    this.maxWidth = 430,
    super.key,
  });

  final Key frameKey;
  final String title;
  final String? subtitle;
  final Widget leading, content;
  final Color tint;
  final List<Widget> actions;
  final double maxWidth, maxHeight;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Dialog(
      backgroundColor: palette.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.sheetRadius),
        side: BorderSide(color: palette.border),
      ),
      child: ConstrainedBox(
        key: frameKey,
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: LayoutBuilder(
            builder: (context, box) {
              final body = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AppDialogHeader(
                    title: title,
                    subtitle: subtitle,
                    leading: leading,
                    tint: tint,
                  ),
                  const SizedBox(height: 16),
                  content,
                ],
              );
              final footer = Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: actions,
              );
              final compact =
                  box.maxHeight < 260 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              // Keep the form mounted when a resize moves the actions into
              // the scroll area. This preserves edits, selection and focus.
              return SingleChildScrollView(
                primary: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: compact ? double.infinity : box.maxHeight,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          primary: false,
                          child: body,
                        ),
                      ),
                      footer,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AppDialogHeader extends StatelessWidget {
  const _AppDialogHeader({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.tint,
  });

  final String title;
  final String? subtitle;
  final Widget leading;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: .10),
            shape: BoxShape.circle,
            border: Border.all(color: tint.withValues(alpha: .18)),
          ),
          child: IconTheme(
            data: IconThemeData(color: tint, size: 20),
            child: leading,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: TextStyle(
                    color: palette.secondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
