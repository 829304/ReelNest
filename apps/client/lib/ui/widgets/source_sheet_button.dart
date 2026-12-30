import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/design_tokens.dart';
import '../theme/source_sheet_palette.dart';

/// Shared confirmation and form action with explicit focus and danger states.
class SourceSheetButton extends StatefulWidget {
  const SourceSheetButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.prominent = false,
    this.outlined = false,
    this.danger = false,
    this.autofocus = false,
    this.focusNode,
    this.height = DesignTokens.prominentButtonHeight,
    this.horizontalPadding = 18,
    super.key,
  });
  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool prominent;
  final bool outlined;
  final bool danger;
  final bool autofocus;
  final FocusNode? focusNode;
  final double height;
  final double horizontalPadding;

  @override
  State<SourceSheetButton> createState() => _SourceSheetButtonState();
}

class _SourceSheetButtonState extends State<SourceSheetButton> {
  final _states = WidgetStatesController();
  bool _scheduled = false;
  @override
  void initState() {
    super.initState();
    _states.addListener(_stateChanged);
  }

  void _stateChanged() {
    // TextButton updates its disabled state during its own build. Rebuild the
    // surrounding decoration after that frame, not an ancestor mid-layout.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_scheduled) return;
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _states.removeListener(_stateChanged);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final enabled = widget.onPressed != null;
    final pressed = enabled && _states.value.contains(WidgetState.pressed);
    final hovered = enabled && _states.value.contains(WidgetState.hovered);
    final focused = enabled && _states.value.contains(WidgetState.focused);
    final theme = Theme.of(context);
    final dangerTint = theme.colorScheme.error;
    final radius = BorderRadius.circular(
      widget.prominent ? widget.height / 2 : DesignTokens.controlRadius,
    );
    final foreground = widget.prominent
        ? (widget.danger ? theme.colorScheme.onError : palette.onAccent)
        : widget.danger
        ? dangerTint
        : palette.secondary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Opacity(
      opacity: enabled ? 1 : .5,
      child: AnimatedScale(
        scale: widget.prominent && pressed && !reduceMotion ? .98 : 1,
        duration: Duration(milliseconds: reduceMotion ? 0 : 120),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: widget.prominent
                ? (widget.danger ? dangerTint : null)
                : widget.danger
                ? dangerTint.withValues(alpha: palette.dark ? .13 : .075)
                : (widget.outlined ? palette.card : palette.control),
            gradient: widget.prominent && !widget.danger
                ? palette.prominentGradient
                : null,
          ),
          child: TextButton(
            statesController: _states,
            autofocus: widget.autofocus,
            focusNode: widget.focusNode,
            onPressed: widget.onPressed,
            style: ButtonStyle(
              foregroundColor: WidgetStatePropertyAll(foreground),
              backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
              textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge),
              minimumSize: WidgetStatePropertyAll(Size(0, widget.height)),
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              splashFactory: NoSplash.splashFactory,
              overlayColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.pressed)
                    ? (widget.danger && !widget.prominent
                          ? dangerTint.withValues(alpha: .13)
                          : Colors.black.withValues(alpha: .07))
                    : states.contains(WidgetState.hovered)
                    ? (widget.danger && !widget.prominent
                          ? dangerTint.withValues(alpha: .07)
                          : Colors.black.withValues(alpha: .035))
                    : Colors.transparent,
              ),
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: focused
                      ? (widget.prominent
                            ? foreground
                            : widget.danger
                            ? dangerTint
                            : palette.accent)
                      : widget.prominent
                      ? foreground.withValues(
                          alpha: hovered || pressed ? .30 : .18,
                        )
                      : widget.outlined
                      ? palette.outline
                      : palette.border,
                  width: focused
                      ? DesignTokens.focusWidth
                      : MediaQuery.highContrastOf(context)
                      ? 1.15
                      : 1,
                ),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: radius),
              ),
            ),
            child: IconTheme(
              data: IconThemeData(color: foreground, size: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    widget.icon!,
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(widget.label, textAlign: TextAlign.center),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
