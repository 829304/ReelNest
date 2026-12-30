import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import '../theme/source_sheet_palette.dart';

/// AppColors.AppSwitchToggleStyle: 44x26 track, 20px thumb, 3px inset.
class SourcePolicySwitch extends StatelessWidget {
  const SourcePolicySwitch({
    required this.label,
    required this.value,
    this.onChanged,
    this.unavailableReason,
    super.key,
  });
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? unavailableReason;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final enabled = onChanged != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final control = Semantics(
      toggled: value,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : .48,
        child: TextButton(
          onPressed: onChanged == null ? null : () => onChanged!(!value),
          style: ButtonStyle(
            padding: const WidgetStatePropertyAll(EdgeInsets.all(3)),
            minimumSize: const WidgetStatePropertyAll(Size(0, 26)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            foregroundColor: WidgetStatePropertyAll(palette.text),
            textStyle: WidgetStatePropertyAll(
              Theme.of(context).textTheme.bodyMedium,
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                width: DesignTokens.focusWidth,
                color: states.contains(WidgetState.focused)
                    ? palette.accent
                    : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label)),
              const SizedBox(width: 10),
              Container(
                width: 44,
                height: 26,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: value ? palette.accent : palette.control,
                  border: Border.all(
                    color: value ? palette.accent : palette.secondary,
                    width: 1,
                  ),
                ),
                child: AnimatedAlign(
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  duration: duration,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: value ? palette.onAccent : palette.secondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return unavailableReason == null
        ? control
        : Tooltip(message: unavailableReason!, child: control);
  }
}
