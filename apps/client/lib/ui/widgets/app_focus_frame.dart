import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';

/// Paint over opaque artwork without adding padding or a second tab stop.
class AppFocusFrame extends StatelessWidget {
  const AppFocusFrame({
    required this.child,
    this.radius = DesignTokens.posterRadius,
    super.key,
  });
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    child: Builder(
      builder: (context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Focus.of(context).hasFocus
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: DesignTokens.focusWidth,
                )
              : null,
        ),
        child: child,
      ),
    ),
  );
}
