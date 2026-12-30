import 'package:flutter/material.dart';

import '../../../../ui/theme/design_tokens.dart';
import '../../../../ui/theme/source_sheet_palette.dart';

/// HomeVividHeader / HomeVividSearchControl: 230x41, radius 13; wrap below
/// the title when the desktop window cannot fit the horizontal arrangement.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    required this.greeting,
    required this.controller,
    required this.onChanged,
    required this.onSubmit,
    super.key,
  });
  final String greeting;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final p = SourceSheetPalette.of(context);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$greeting，欢迎回来',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.secondary,
          ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: '今天，'),
              WidgetSpan(
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (rect) => const LinearGradient(
                    colors: [
                      Color(0xFF36BFFA),
                      Color(0xFF2E90FA),
                      Color(0xFFFF9F45),
                      Color(0xFFFF5C8A),
                    ],
                  ).createShader(rect),
                  child: const Text(
                    '为你精选',
                    style: TextStyle(fontSize: 29, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const TextSpan(text: '了一份片单'),
            ],
          ),
          style: const TextStyle(fontSize: 29, fontWeight: FontWeight.w900),
        ),
      ],
    );
    final search = HomeSearchField(
      controller: controller,
      onChanged: onChanged,
      onSubmit: onSubmit,
    );
    // Measure the actual title, rather than guessing a width for Chinese fonts.
    final painter = TextPainter(
      text: TextSpan(
        text: '今天，为你精选了一份片单',
        style: DefaultTextStyle.of(context).style
            .copyWith(fontSize: 29, fontWeight: FontWeight.w900),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final titleWidth = painter.width;
    painter.dispose();
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth >= titleWidth + 262
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: title),
                const SizedBox(width: 20),
                search,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 14), search],
            ),
    );
  }
}

class HomeSearchField extends StatefulWidget {
  const HomeSearchField({
    required this.controller,
    required this.onChanged,
    required this.onSubmit,
    this.focusNode,
    super.key,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;
  final FocusNode? focusNode;
  @override
  State<HomeSearchField> createState() => _HomeSearchFieldState();
}

class _HomeSearchFieldState extends State<HomeSearchField> {
  bool _searchFocused = false;
  @override
  Widget build(BuildContext context) {
    final p = SourceSheetPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (_searchFocused != focused) {
          setState(() => _searchFocused = focused);
        }
      },
      child: AnimatedContainer(
        key: const ValueKey('home-search-surface'),
        width: widget.focusNode == null ? 230 : 260,
        height: widget.focusNode == null
            ? DesignTokens.searchFieldHeight
            : DesignTokens.searchHeight(MediaQuery.textScalerOf(context)),
        duration: reduced ? Duration.zero : DesignTokens.hoverMotion,
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(
            widget.focusNode == null ? 13 : 22,
          ),
          border: DesignTokens.focusBorder(
            focused: _searchFocused,
            accent: p.accent,
            idle: p.outline,
          ),
          boxShadow: [
            BoxShadow(
              color: (_searchFocused ? p.accent : Colors.black).withValues(
                alpha: _searchFocused ? .14 : .08,
              ),
              blurRadius: _searchFocused ? 18 : 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              child: Icon(
                Icons.search,
                key: ValueKey(_searchFocused),
                size: 16,
                color: _searchFocused ? p.accent : p.secondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('home-search-field'),
                controller: widget.controller,
                focusNode: widget.focusNode,
                onChanged: widget.onChanged,
                onSubmitted: (_) => widget.onSubmit(),
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 13, color: p.text),
                decoration: InputDecoration(
                  hintText: '搜索全部媒体',
                  hintMaxLines: 1,
                  hintStyle: TextStyle(fontSize: 13, color: p.secondary),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (widget.focusNode != null)
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, _) {
                  if (value.text.isEmpty) {
                    if (_searchFocused ||
                        MediaQuery.sizeOf(context).width < 900 ||
                        MediaQuery.textScalerOf(context).scale(12) > 16) {
                      return const SizedBox.shrink();
                    }
                    return Text(
                      Theme.of(context).platform == TargetPlatform.macOS
                          ? '⌘ K'
                          : 'Ctrl K',
                      style: TextStyle(fontSize: 12, color: p.secondary),
                    );
                  }
                  return IconButton(
                    tooltip: '清空全局搜索',
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 28,
                    ),
                    onPressed: () {
                      widget.controller.clear();
                      widget.onSubmit();
                    },
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
