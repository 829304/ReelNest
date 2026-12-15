import 'package:flutter/material.dart';

import '../theme/source_sheet_palette.dart';

class MediaDetailSection extends StatelessWidget {
  const MediaDetailSection({
    required this.title,
    required this.icon,
    required this.palette,
    required this.child,
    this.headerTrailing,
    this.bottomGap = 20,
    this.headerGap = 13,
    this.titleSize = 13,
    this.titleWeight = FontWeight.w600,
    this.iconSize = 16,
    this.useThemeIconColor = false,
    super.key,
  });

  final String title;
  final IconData icon;
  final SourceSheetPalette palette;
  final Widget child;
  final Widget? headerTrailing;
  final double bottomGap, headerGap, titleSize, iconSize;
  final FontWeight titleWeight;
  final bool useThemeIconColor;

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: iconSize,
                  color: useThemeIconColor ? null : palette.menuText,
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: titleSize,
                    fontWeight: titleWeight,
                  ),
                ),
                if (headerTrailing case final trailing?) ...[
                  const Spacer(),
                  trailing,
                ],
              ],
            ),
            SizedBox(height: headerGap),
            child,
          ],
        ),
      ),
    );
    return bottomGap == 0
        ? card
        : Padding(
            padding: EdgeInsets.only(bottom: bottomGap),
            child: card,
          );
  }
}
