import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../ui/ios/ios_components.dart';
import '../ui/ios/ios_theme.dart';

class IosShellDestination {
  const IosShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const iosShellDestinations = [
  IosShellDestination(
    label: '首页',
    icon: CupertinoIcons.house,
    selectedIcon: CupertinoIcons.house_fill,
  ),
  IosShellDestination(
    label: '媒体库',
    icon: CupertinoIcons.rectangle_stack,
    selectedIcon: CupertinoIcons.rectangle_stack_fill,
  ),
  IosShellDestination(
    label: '搜索',
    icon: CupertinoIcons.search,
    selectedIcon: CupertinoIcons.search,
  ),
  IosShellDestination(
    label: '设置',
    icon: CupertinoIcons.gear_alt,
    selectedIcon: CupertinoIcons.gear_alt_fill,
  ),
];

/// Four-tab iPhone shell: 首页 / 媒体库 / 搜索 / 设置.
///
/// Keeps the branch state via the supplied [GoRouter] indexed stack child and
/// overlays a translucent tab bar so content can scroll beneath it.
class IosShell extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IosBlurBar(
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: iosTabBarHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (
                      var index = 0;
                      index < iosShellDestinations.length;
                      index++
                    )
                      Expanded(
                        child: _IosTabItem(
                          key: ValueKey(
                            'ios-tab-${switch (index) {
                              0 => 'home',
                              1 => 'library',
                              2 => 'search',
                              _ => 'settings',
                            }}',
                          ),
                          destination: iosShellDestinations[index],
                          selected: selectedIndex == index,
                          accent: p.accent,
                          inactive: p.tertiaryLabel,
                          onTap: () {
                            if (selectedIndex == index) return;
                            HapticFeedback.selectionClick();
                            onSelected(index);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _IosTabItem extends StatelessWidget {
  const _IosTabItem({
    required this.destination,
    required this.selected,
    required this.accent,
    required this.inactive,
    required this.onTap,
    super.key,
  });

  final IosShellDestination destination;
  final bool selected;
  final Color accent;
  final Color inactive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? accent : inactive;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? destination.selectedIcon : destination.icon,
              size: 22,
              color: color,
            ),
            const SizedBox(height: 2),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosText.tabLabel(IosPalette.of(context))
                  .copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
