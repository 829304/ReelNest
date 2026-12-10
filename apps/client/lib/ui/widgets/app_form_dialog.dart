import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/source_sheet_palette.dart';
import 'source_sheet_button.dart';

/// Shared editor/dialog surface used by desktop secondary flows.
///
/// It deliberately avoids Material's default [AlertDialog] chrome so every
/// form keeps ReelNest's radius, border, focus and dark-theme treatment.
class AppFormDialog extends StatelessWidget {
  const AppFormDialog({
    required this.title,
    required this.content,
    required this.primaryLabel,
    required this.onPrimary,
    this.subtitle,
    this.leading,
    this.primaryEnabled = true,
    this.busy = false,
    this.cancelLabel = '取消',
    this.maxWidth = 430,
    this.primaryKey = const ValueKey('app-form-primary'),
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget content;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool primaryEnabled;
  final bool busy;
  final String cancelLabel;
  final double maxWidth;
  final Key primaryKey;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final primary = primaryEnabled && !busy ? onPrimary : null;
    return Dialog(
      backgroundColor: palette.page,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!busy) Navigator.of(context).maybePop();
          },
        },
        child: ConstrainedBox(
          key: const ValueKey('app-form-dialog'),
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 620),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 19, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AppDialogHeader(
                  title: title,
                  subtitle: subtitle,
                  leading: leading,
                ),
                const SizedBox(height: 16),
                Flexible(child: SingleChildScrollView(child: content)),
                const SizedBox(height: 17),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    SourceSheetButton(
                      key: const ValueKey('app-form-cancel'),
                      label: cancelLabel,
                      outlined: true,
                      autofocus: false,
                      height: 36,
                      horizontalPadding: 15,
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).maybePop(),
                    ),
                    SourceSheetButton(
                      key: primaryKey,
                      label: busy ? '正在处理…' : primaryLabel,
                      prominent: true,
                      height: 36,
                      horizontalPadding: 15,
                      icon: busy
                          ? const SizedBox.square(
                              dimension: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: Colors.white,
                              ),
                            )
                          : null,
                      onPressed: primary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppDialogHeader extends StatelessWidget {
  const _AppDialogHeader({
    required this.title,
    required this.subtitle,
    required this.leading,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.selectedTint.withValues(alpha: .10),
            shape: BoxShape.circle,
            border: Border.all(
              color: palette.selectedTint.withValues(alpha: .18),
            ),
          ),
          child: IconTheme(
            data: IconThemeData(color: palette.selectedTint, size: 20),
            child: leading ?? const Icon(Icons.edit_outlined),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.secondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class AppDialogTextField extends StatelessWidget {
  const AppDialogTextField({
    required this.label,
    required this.controller,
    this.focusNode,
    this.enabled = true,
    this.error = false,
    this.obscureText = false,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    Key? key,
  }) : fieldKey = key,
       super(key: null);

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final bool error;
  final bool obscureText;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = SourceSheetPalette(theme.brightness == Brightness.dark);
    final tint = error ? theme.colorScheme.error : palette.selectedTint;
    final idleBorder = error
        ? theme.colorScheme.error.withValues(alpha: .72)
        : palette.border;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: idleBorder),
    );
    return Semantics(
      textField: true,
      label: label,
      enabled: enabled,
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        autofocus: autofocus,
        obscureText: obscureText,
        enableSuggestions: !obscureText,
        autocorrect: !obscureText,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        inputFormatters: inputFormatters,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: TextStyle(fontSize: 13, color: palette.text),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: palette.control,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: border,
          enabledBorder: border,
          disabledBorder: border.copyWith(
            borderSide: BorderSide(
              color: palette.border.withValues(alpha: .62),
            ),
          ),
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: tint, width: 1.25),
          ),
        ),
      ),
    );
  }
}

/// Reserves a stable feedback area so validation and async errors never move
/// fields or actions. Reduce Motion disables the cross-fade.
class AppDialogFeedbackSlot extends StatelessWidget {
  const AppDialogFeedbackSlot({
    this.message,
    this.error = false,
    this.height = 48,
    super.key,
  });

  final String? message;
  final bool error;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final tint = error
        ? Theme.of(context).colorScheme.error
        : palette.secondary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      key: const ValueKey('app-dialog-feedback-slot'),
      height: height,
      child: AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 150),
        child: message == null
            ? const SizedBox.shrink(key: ValueKey('app-dialog-feedback-empty'))
            : Align(
                key: ValueKey('app-dialog-feedback-$message'),
                alignment: Alignment.centerLeft,
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, height: 1.35, color: tint),
                  ),
                ),
              ),
      ),
    );
  }
}
