import 'package:flutter/material.dart';

import '../../../../ui/theme/source_sheet_palette.dart';

class HomeInlineNotice extends StatelessWidget {
  const HomeInlineNotice({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
    super.key,
  });

  final bool compact;
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(13, 10, 9, 10)
          : const EdgeInsets.fromLTRB(14, 11, 10, 11),
      decoration: BoxDecoration(
        color: palette.cleanPanelFill,
        borderRadius: BorderRadius.circular(compact ? 12 : 13),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: palette.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: palette.secondary,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            SizedBox(width: compact ? 8 : 10),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: palette.accent,
                minimumSize: const Size(0, 32),
                padding: compact
                    ? const EdgeInsets.fromLTRB(13, 10, 9, 10)
                    : const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
