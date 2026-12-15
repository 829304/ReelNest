import 'package:flutter/material.dart';

import '../theme/source_sheet_palette.dart';

class LibraryControlBar extends StatelessWidget {
  const LibraryControlBar({
    required this.palette,
    required this.remote,
    super.key,
    required this.filters,
    required this.trailing,
  });
  final bool remote;
  final SourceSheetPalette palette;
  final List<Widget> filters, trailing;
  @override
  Widget build(BuildContext context) {
    final prefix = remote ? 'emby' : 'local';
    final group = Container(
      key: ValueKey('$prefix-library-watch-filters'),
      padding: const EdgeInsets.all(5),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: palette.control,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border, width: .8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < filters.length; i++) ...[
            if (i > 0) const SizedBox(width: 7),
            filters[i],
          ],
        ],
      ),
    );
    final tail = Wrap(
      spacing: 7,
      runSpacing: 7,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: trailing,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border, width: .8),
        boxShadow: remote
            ? [
                BoxShadow(
                  color: palette.shadow.withValues(
                    alpha: palette.dark ? .13 : .035,
                  ),
                  blurRadius: 18,
                  offset: const Offset(0, 7),
                ),
              ]
            : null,
      ),
      child: LayoutBuilder(
        builder: (_, constraints) => constraints.maxWidth >= 720
            ? Row(
                children: [
                  group,
                  const SizedBox(width: 18),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: tail),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    key: ValueKey('$prefix-library-filter-scroll'),
                    scrollDirection: Axis.horizontal,
                    child: group,
                  ),
                  if (trailing.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Align(alignment: Alignment.centerRight, child: tail),
                  ],
                ],
              ),
      ),
    );
  }
}

Widget libraryScrollToTop(
  BuildContext context,
  SourceSheetPalette palette,
  ScrollController controller, {
  required bool remote,
}) => Material(
  key: remote
      ? const ValueKey('emby-library-scroll-to-top')
      : const ValueKey('source-library-scroll-to-top'),
  color: palette.card.withValues(alpha: .94),
  elevation: 0,
  shadowColor: remote ? Colors.black.withValues(alpha: .18) : null,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(19),
    side: BorderSide(color: palette.border, width: .8),
  ),
  clipBehavior: Clip.antiAlias,
  child: IconButton(
    tooltip: '返回顶部',
    onPressed: () {
      if (!controller.hasClients) return;
      controller.animateTo(
        0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    },
    icon: Icon(Icons.arrow_upward_rounded, size: 18, color: palette.menuText),
    constraints: const BoxConstraints.tightFor(width: 38, height: 38),
    padding: EdgeInsets.zero,
    splashRadius: remote ? 19 : null,
  ),
);
