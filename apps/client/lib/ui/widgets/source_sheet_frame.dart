import 'package:flutter/material.dart';

import '../theme/source_sheet_palette.dart';
import 'app_sheet.dart';
import 'source_icons.dart';

/// Shared dialog chrome for source configuration and remote library sheets.
/// URL sources use their link icon and a taller maximum height.
class SourceSheetFrame extends StatelessWidget {
  const SourceSheetFrame({
    required this.title,
    required this.subtitle,
    required this.children,
    required this.actions,
    this.icon = const SourceTitleIcon(),
    this.maxWidth = AppSheetMetrics.wideWidth,
    this.maxHeight = 700,
    this.busy = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final Widget icon;
  final double maxWidth;
  final double maxHeight;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final sourcePalette = SourceSheetPalette.of(context);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: sourcePalette.page,
        elevation: 0,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: sourcePalette.border),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetHeader(title: title, subtitle: subtitle, icon: icon),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
                AppSheetActionFooter(
                  panelBorder: sourcePalette.panelBorder,
                  solarLightTint: sourcePalette.solar,
                  actions: actions,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
