import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Theme;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/home/application/ios_detail_artwork_providers.dart';
import '../ui/ios/ios_components.dart';
import '../ui/ios/ios_theme.dart';
import 'ios_dock.dart';

class IosShellDestination {
  const IosShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.keyName,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String keyName;
}

/// The four destinations inside the floating pill. Search is a separate
/// circular button to its right (branch index [iosSearchBranchIndex]).
const iosShellDestinations = [
  IosShellDestination(
    label: '首页',
    icon: CupertinoIcons.house,
    selectedIcon: CupertinoIcons.house_fill,
    keyName: 'home',
  ),
  IosShellDestination(
    label: '媒体库',
    icon: CupertinoIcons.rectangle_stack,
    selectedIcon: CupertinoIcons.rectangle_stack_fill,
    keyName: 'library',
  ),
  IosShellDestination(
    label: '最近',
    icon: CupertinoIcons.clock,
    selectedIcon: CupertinoIcons.clock_fill,
    keyName: 'recent',
  ),
  IosShellDestination(
    label: '我的',
    icon: CupertinoIcons.person,
    selectedIcon: CupertinoIcons.person_fill,
    keyName: 'settings',
  ),
];

const int iosSearchBranchIndex = 4;
const double _dockGap = 10;

/// Five-branch iPhone shell: a floating pill with 首页 / 媒体库 / 最近 / 我的
/// and a separate glass search circle on the right.
///
/// Scrolling down on the home page collapses the pill into a single circular
/// home button; scrolling back to the top or tapping the home button expands
/// it again. Tapping home while expanded scrolls the home page to the top.
class IosShell extends ConsumerStatefulWidget {
  const IosShell({
    required this.selectedIndex,
    required this.onSelected,
    required this.child,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  ConsumerState<IosShell> createState() => _IosShellState();
}

class _IosShellState extends ConsumerState<IosShell> {
  @override
  void didUpdateWidget(IosShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(iosDockCollapsedProvider.notifier).expand();
      });
    }
  }

  void _select(int index) {
    HapticFeedback.selectionClick();
    ref.read(iosDockCollapsedProvider.notifier).expand();
    if (widget.selectedIndex == index) return;
    widget.onSelected(index);
  }

  void _onDestinationTap(int index) {
    final collapsed = ref.read(iosDockCollapsedProvider);
    if (index == 0) {
      HapticFeedback.selectionClick();
      if (collapsed) {
        // Minimized dock: the home button expands the pill first.
        ref.read(iosDockCollapsedProvider.notifier).expand();
        if (widget.selectedIndex != 0) widget.onSelected(0);
        return;
      }
      // Expanded dock: tapping home returns to the hero poster.
      if (widget.selectedIndex != 0) widget.onSelected(0);
      ref.read(iosHomeScrollToTopProvider).request();
      return;
    }
    _select(index);
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final collapsed = ref.watch(iosDockCollapsedProvider);
    final bottom = iosDockBottom(context);
    final ambient = widget.selectedIndex == 0
        ? ref.watch(iosHomeAmbientProvider)
        : null;
    final dynamicForeground = ambient == null
        ? null
        : ambient.isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF171717);
    final foreground = dynamicForeground ?? p.label;
    final accent = dynamicForeground ?? p.accent;
    final inactive =
        dynamicForeground?.withValues(alpha: .62) ?? p.secondaryLabel;
    final tint = ambient == null
        ? (dark ? const Color(0xB31A1510) : const Color(0xBFFFFDF9))
        : (ambient.isDark
              ? const Color(0x99202024)
              : const Color(0x99FFFFFF));
    final border = ambient == null
        ? (dark ? const Color(0x3DFFFFFF) : const Color(0xE6FFFFFF))
        : (ambient.isDark
              ? const Color(0x38FFFFFF)
              : const Color(0x80FFFFFF));
    final selectedFill = ambient == null
        ? (dark ? const Color(0xD93A2B16) : const Color(0xD9F6E5C7))
        : (ambient.isDark
              ? const Color(0x33FFFFFF)
              : const Color(0x66FFFFFF));
    final miniColor = dynamicForeground ?? p.label;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          left: 16,
          right: 16,
          bottom: bottom,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final expandedWidth =
                  constraints.maxWidth - iosTabBarHeight - _dockGap;
              return Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _IosDockPill(
                        expandedWidth: expandedWidth,
                        collapsed: collapsed,
                        selectedIndex: widget.selectedIndex,
                        destinations: iosShellDestinations,
                        accent: accent,
                        inactive: inactive,
                        tint: tint,
                        border: border,
                        selectedFill: selectedFill,
                        miniColor: miniColor,
                        reduced: reduced,
                        onDestinationTap: _onDestinationTap,
                      ),
                    ),
                  ),
                  const SizedBox(width: _dockGap),
                  _IosDockSearchButton(
                    size: iosTabBarHeight,
                    selected: widget.selectedIndex == iosSearchBranchIndex,
                    foreground: widget.selectedIndex == iosSearchBranchIndex
                        ? accent
                        : foreground,
                    tint: tint,
                    border: border,
                    onTap: () => _select(iosSearchBranchIndex),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IosDockPill extends StatelessWidget {
  const _IosDockPill({
    required this.expandedWidth,
    required this.collapsed,
    required this.selectedIndex,
    required this.destinations,
    required this.accent,
    required this.inactive,
    required this.tint,
    required this.border,
    required this.selectedFill,
    required this.miniColor,
    required this.reduced,
    required this.onDestinationTap,
  });

  final double expandedWidth;
  final bool collapsed;
  final int selectedIndex;
  final List<IosShellDestination> destinations;
  final Color accent;
  final Color inactive;
  final Color tint;
  final Color border;
  final Color selectedFill;
  final Color miniColor;
  final bool reduced;
  final ValueChanged<int> onDestinationTap;

  @override
  Widget build(BuildContext context) {
    final collapsedWidth = iosTabBarHeight;
    final target = collapsed ? collapsedWidth : expandedWidth;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: expandedWidth, end: target),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, width, _) {
        final span = expandedWidth - collapsedWidth;
        final reveal = span <= 0
            ? 1.0
            : ((width - collapsedWidth) / span).clamp(0.0, 1.0);
        return SizedBox(
          width: width,
          height: iosTabBarHeight,
          child: IosGlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(999)),
            tint: tint,
            borderColor: border,
            blur: 30,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: expandedWidth,
                maxWidth: expandedWidth,
                minHeight: iosTabBarHeight,
                maxHeight: iosTabBarHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      ignoring: reveal < .4,
                      child: Opacity(
                        opacity: reveal,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (
                              var index = 0;
                              index < destinations.length;
                              index++
                            )
                              Expanded(
                                child: _IosTabItem(
                                  key: ValueKey(
                                    'ios-tab-${destinations[index].keyName}',
                                  ),
                                  destination: destinations[index],
                                  selected: selectedIndex == index,
                                  accent: accent,
                                  inactive: inactive,
                                  selectedFill: selectedFill,
                                  onTap: () => onDestinationTap(index),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: collapsedWidth,
                      child: IgnorePointer(
                        ignoring: reveal > .6,
                        child: Opacity(
                          opacity: (1 - reveal * 1.4).clamp(0.0, 1.0),
                          child: Semantics(
                            button: true,
                            label: '首页，展开导航栏',
                            excludeSemantics: true,
                            child: GestureDetector(
                              key: const ValueKey('ios-tab-home-mini'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onDestinationTap(0),
                              child: Center(
                                child: Icon(
                                  CupertinoIcons.house_fill,
                                  size: 22,
                                  color: miniColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _IosDockSearchButton extends StatelessWidget {
  const _IosDockSearchButton({
    required this.size,
    required this.selected,
    required this.foreground,
    required this.tint,
    required this.border,
    required this.onTap,
  });

  final double size;
  final bool selected;
  final Color foreground;
  final Color tint;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '搜索',
      excludeSemantics: true,
      child: CupertinoButton(
        key: const ValueKey('ios-tab-search'),
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: onTap,
        child: IosGlassSurface(
          borderRadius: const BorderRadius.all(Radius.circular(999)),
          tint: tint,
          borderColor: border,
          blur: 30,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(CupertinoIcons.search, size: 22, color: foreground),
          ),
        ),
      ),
    );
  }
}

class _IosTabItem extends StatelessWidget {
  const _IosTabItem({
    required this.destination,
    required this.selected,
    required this.accent,
    required this.inactive,
    required this.selectedFill,
    required this.onTap,
    super.key,
  });

  final IosShellDestination destination;
  final bool selected;
  final Color accent;
  final Color inactive;
  final Color selectedFill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final color = selected ? accent : inactive;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          child: AnimatedContainer(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: selected ? selectedFill : const Color(0x00000000),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  size: 21,
                  color: color,
                ),
                const SizedBox(height: 1),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.tabLabel(p).copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
