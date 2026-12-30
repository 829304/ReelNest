import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'app_palette.dart';
import 'design_tokens.dart';

abstract final class AppTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final palette = isLight
        ? const AppPalette.light()
        : const AppPalette.dark();
    final colors =
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ).copyWith(
          primary: palette.iconGlyph,
          onPrimary: palette.onAccent,
          primaryContainer: palette.selected,
          onPrimaryContainer: palette.accent,
          secondary: palette.accent,
          onSecondary: palette.onAccent,
          secondaryContainer: palette.selected,
          onSecondaryContainer: palette.accent,
          error: Color(isLight ? 0xFFC43C3C : 0xFFFF6B62),
          onError: Color(isLight ? 0xFFFFFFFF : 0xFF290400),
          surfaceTint: Colors.transparent,
          surfaceContainerHighest: palette.control,
          surface: palette.surface,
          onSurface: palette.title,
          onSurfaceVariant: palette.secondary,
          outline: palette.border,
          outlineVariant: palette.border,
          surfaceContainerLowest: palette.page,
          surfaceContainerLow: palette.sidebarBottom,
          surfaceContainer: palette.control,
          surfaceContainerHigh: palette.surface,
        );
    final baseText = TextTheme(
      displayLarge: TextStyle(
        fontSize: DesignTokens.heroTitle,
        fontWeight: FontWeight.w700,
        color: palette.title,
        height: 1.15,
      ),
      headlineLarge: TextStyle(
        fontSize: DesignTokens.largeTitle,
        height: 1.16,
        fontWeight: FontWeight.bold,
        color: palette.title,
      ),
      titleLarge: TextStyle(
        fontSize: DesignTokens.sectionTitle,
        height: 1.24,
        fontWeight: FontWeight.w600,
        color: palette.title,
      ),
      titleMedium: TextStyle(
        fontSize: DesignTokens.body,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: palette.title,
      ),
      bodyLarge: TextStyle(
        fontSize: DesignTokens.body,
        height: 1.42,
        color: palette.body,
      ),
      bodyMedium: TextStyle(
        fontSize: DesignTokens.body,
        height: 1.42,
        color: palette.body,
      ),
      bodySmall: TextStyle(
        fontSize: DesignTokens.callout,
        height: 1.36,
        color: palette.secondary,
      ),
      labelLarge: TextStyle(
        fontSize: DesignTokens.body,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: palette.body,
      ),
      labelMedium: TextStyle(
        fontSize: DesignTokens.callout,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: palette.secondary,
      ),
      labelSmall: TextStyle(
        fontFeatures: const [FontFeature.tabularFigures()],
        fontSize: DesignTokens.caption,
        height: 1.18,
        fontWeight: FontWeight.w600,
        color: palette.subtle,
      ),
    );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
    );
    Color standardBackground(Set<WidgetState> states, {bool outlined = false}) {
      if (states.contains(WidgetState.disabled)) {
        return (outlined ? palette.surface : palette.control).withValues(
          alpha: DesignTokens.disabledControlOpacity,
        );
      }
      if (states.contains(WidgetState.pressed)) {
        return Color.lerp(
          outlined ? palette.surface : palette.control,
          palette.title,
          isLight ? .08 : .12,
        )!;
      }
      if (states.contains(WidgetState.hovered)) {
        return Color.lerp(
          outlined ? palette.surface : palette.control,
          palette.iconGlyph,
          isLight ? .035 : .07,
        )!;
      }
      return outlined ? palette.surface : palette.control;
    }

    Color standardForeground(Set<WidgetState> states) =>
        states.contains(WidgetState.disabled)
        ? palette.secondary.withValues(
            alpha: DesignTokens.disabledControlOpacity,
          )
        : palette.secondary;

    BorderSide standardSide(Set<WidgetState> states, {bool prominent = false}) {
      if (states.contains(WidgetState.focused)) {
        return BorderSide(
          color: prominent ? palette.onAccent : palette.accent,
          width: DesignTokens.focusWidth,
        );
      }
      if (prominent) {
        return BorderSide(
          color: palette.onAccent.withValues(
            alpha:
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.pressed)
                ? .30
                : .18,
          ),
        );
      }
      return BorderSide(color: palette.border);
    }

    final standardTextStyle = WidgetStatePropertyAll(baseText.labelLarge);
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };
    return ThemeData(
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...const PageTransitionsTheme().builders,
          TargetPlatform.windows: const _DesktopFade(),
          TargetPlatform.linux: const _DesktopFade(),
          TargetPlatform.macOS: const _MacTransition(),
        },
      ),
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colors,
      extensions: [palette],
      scaffoldBackgroundColor: palette.page,
      canvasColor: palette.page,
      hoverColor: palette.hoverFill.withValues(alpha: isLight ? .82 : .92),
      focusColor: palette.iconGlyph.withValues(alpha: isLight ? .14 : .22),
      splashFactory: NoSplash.splashFactory,
      splashColor: palette.iconGlyph.withValues(alpha: .08),
      highlightColor: palette.iconGlyph.withValues(alpha: .06),
      textTheme: baseText,
      iconTheme: IconThemeData(color: palette.secondary, size: 18),
      dividerTheme: DividerThemeData(
        color: palette.rowDivider,
        thickness: .8,
        space: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: palette.shadow.withValues(alpha: isLight ? .11 : .28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
          side: BorderSide(color: palette.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, DesignTokens.prominentButtonHeight),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: standardTextStyle,
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => palette.onAccent.withValues(
              alpha: states.contains(WidgetState.disabled)
                  ? DesignTokens.disabledControlOpacity
                  : 1,
            ),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            final base = palette.prominentStart;
            if (states.contains(WidgetState.disabled)) {
              return base.withValues(
                alpha: DesignTokens.disabledControlOpacity,
              );
            }
            if (states.contains(WidgetState.pressed)) {
              return Color.lerp(base, Colors.black, .07);
            }
            if (states.contains(WidgetState.hovered)) {
              return Color.lerp(base, palette.prominentEnd, .24);
            }
            return base;
          }),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(
            (states) => standardSide(states, prominent: true),
          ),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, DesignTokens.defaultButtonHeight),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: WidgetStateProperty.resolveWith(standardForeground),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => standardBackground(states, outlined: true),
          ),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(standardSide),
          textStyle: standardTextStyle,
          shape: WidgetStatePropertyAll(controlShape),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, DesignTokens.defaultButtonHeight),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: WidgetStateProperty.resolveWith(standardForeground),
          backgroundColor: WidgetStateProperty.resolveWith(standardBackground),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(standardSide),
          textStyle: standardTextStyle,
          shape: WidgetStatePropertyAll(controlShape),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          fixedSize: const WidgetStatePropertyAll(
            Size.square(DesignTokens.plainIconButtonSize),
          ),
          minimumSize: const WidgetStatePropertyAll(
            Size.square(DesignTokens.minimumControlHeight),
          ),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: WidgetStateProperty.resolveWith(standardForeground),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return Colors.transparent;
            }
            if (states.contains(WidgetState.pressed)) {
              return palette.control.withValues(alpha: isLight ? .92 : .78);
            }
            if (states.contains(WidgetState.hovered)) {
              return palette.hoverFill.withValues(alpha: isLight ? .82 : .92);
            }
            return Colors.transparent;
          }),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(
                    color: palette.iconGlyph,
                    width: DesignTokens.focusWidth,
                  )
                : BorderSide.none,
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, DesignTokens.defaultButtonHeight),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 13),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return palette.secondary.withValues(
                alpha: DesignTokens.disabledControlOpacity,
              );
            }
            return states.contains(WidgetState.selected)
                ? palette.iconGlyph
                : palette.secondary;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return palette.control.withValues(
                alpha: DesignTokens.disabledControlOpacity,
              );
            }
            if (states.contains(WidgetState.selected)) {
              return palette.iconChip;
            }
            if (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered)) {
              return palette.hoverFill;
            }
            return palette.surface;
          }),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.focused)
                  ? palette.iconGlyph
                  : palette.border,
              width: states.contains(WidgetState.focused)
                  ? DesignTokens.focusWidth
                  : 1,
            ),
          ),
          textStyle: standardTextStyle,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.control,
        selectedColor: palette.iconChip,
        disabledColor: palette.control.withValues(
          alpha: DesignTokens.disabledControlOpacity,
        ),
        checkmarkColor: palette.iconGlyph,
        labelStyle: baseText.bodySmall,
        secondaryLabelStyle: baseText.bodySmall?.copyWith(
          color: palette.iconGlyph,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: palette.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      ),
      listTileTheme: ListTileThemeData(
        tileColor: palette.surface,
        selectedTileColor: palette.iconChip,
        textColor: palette.body,
        selectedColor: palette.iconGlyph,
        iconColor: palette.secondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        minLeadingWidth: 24,
        horizontalTitleGap: 10,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.searchFill,
        labelStyle: baseText.bodyMedium?.copyWith(color: palette.secondary),
        floatingLabelStyle: baseText.bodySmall?.copyWith(
          color: palette.iconGlyph,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: baseText.bodyMedium?.copyWith(
          color: palette.searchPlaceholder,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide(color: palette.border, width: .8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide(
            color: palette.iconGlyph,
            width: DesignTokens.focusWidth,
          ),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide(
            color: palette.border.withValues(
              alpha: DesignTokens.disabledControlOpacity,
            ),
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide(color: colors.error.withValues(alpha: .72)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          borderSide: BorderSide(
            color: colors.error,
            width: DesignTokens.focusWidth,
          ),
        ),
        prefixIconColor: palette.secondary,
        suffixIconColor: palette.secondary,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.iconGlyph,
        selectionColor: palette.iconGlyph.withValues(
          alpha: isLight ? .20 : .28,
        ),
        selectionHandleColor: palette.iconGlyph,
      ),
      checkboxTheme: CheckboxThemeData(
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.focused)
                ? palette.iconGlyph
                : palette.secondary.withValues(alpha: .64),
            width: states.contains(WidgetState.focused)
                ? DesignTokens.focusWidth
                : 1,
          ),
        ),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.control.withValues(
              alpha: DesignTokens.disabledControlOpacity,
            );
          }
          if (states.contains(WidgetState.selected)) return palette.iconGlyph;
          if (states.contains(WidgetState.hovered)) return palette.hoverFill;
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(palette.onAccent),
        overlayColor: WidgetStatePropertyAll(
          palette.iconGlyph.withValues(alpha: .08),
        ),
      ),
      radioTheme: RadioThemeData(
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.subtle.withValues(
              alpha: DesignTokens.disabledControlOpacity,
            );
          }
          return states.contains(WidgetState.selected)
              ? palette.iconGlyph
              : palette.secondary;
        }),
        overlayColor: WidgetStatePropertyAll(
          palette.iconGlyph.withValues(alpha: .08),
        ),
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.surface.withValues(
              alpha: DesignTokens.disabledControlOpacity,
            );
          }
          return states.contains(WidgetState.selected)
              ? palette.onAccent
              : palette.secondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return palette.control.withValues(
              alpha: DesignTokens.disabledControlOpacity,
            );
          }
          return states.contains(WidgetState.selected)
              ? palette.iconGlyph
              : palette.control;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? palette.iconGlyph
              : palette.border,
        ),
        overlayColor: WidgetStatePropertyAll(
          palette.iconGlyph.withValues(alpha: .08),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: palette.iconGlyph,
        inactiveTrackColor: palette.control,
        disabledActiveTrackColor: palette.iconGlyph.withValues(
          alpha: DesignTokens.disabledControlOpacity,
        ),
        disabledInactiveTrackColor: palette.control.withValues(
          alpha: DesignTokens.disabledControlOpacity,
        ),
        thumbColor: palette.iconGlyph,
        overlayColor: palette.iconGlyph.withValues(alpha: .10),
        trackHeight: 3,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.iconGlyph,
        linearTrackColor: palette.control,
        circularTrackColor: palette.control,
        linearMinHeight: 4,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: palette.shadow.withValues(alpha: isLight ? .16 : .34),
        elevation: 7,
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        position: PopupMenuPosition.under,
        iconColor: palette.secondary,
        iconSize: 17,
        textStyle: baseText.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
          side: BorderSide(color: palette.border),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(palette.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: WidgetStatePropertyAll(
            palette.shadow.withValues(alpha: isLight ? .16 : .34),
          ),
          elevation: const WidgetStatePropertyAll(7),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: 6),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
              side: BorderSide(color: palette.border),
            ),
          ),
        ),
      ),
      menuButtonTheme: MenuButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.subtle
                : palette.body,
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.subtle
                : palette.secondary,
          ),
          overlayColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused)
                ? palette.hoverFill
                : Colors.transparent,
          ),
          textStyle: WidgetStatePropertyAll(baseText.bodyMedium),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: baseText.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: baseText.bodyMedium?.copyWith(
          color: palette.secondary,
          height: 1.5,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.sheetRadius),
          side: BorderSide(color: palette.border),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        textStyle: baseText.bodySmall?.copyWith(color: palette.title),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: palette.shadow.withValues(alpha: isLight ? .12 : .30),
              blurRadius: 10,
              offset: const Offset(0, 5),
            ),
          ],
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.title,
        contentTextStyle: baseText.bodyMedium?.copyWith(color: palette.page),
        actionTextColor: palette.page,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        ),
      ),
      scrollbarTheme: desktop
          ? desktopScrollbar(palette)
          : ScrollbarThemeData(
              thickness: const WidgetStatePropertyAll(6),
              radius: const Radius.circular(4),
              thumbColor: WidgetStateProperty.resolveWith(
                (states) => palette.subtle.withValues(
                  alpha: states.contains(WidgetState.hovered) ? .58 : .34,
                ),
              ),
            ),
    );
  }

  static ScrollbarThemeData desktopScrollbar(AppPalette palette) =>
      ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged)
              ? 9
              : states.contains(WidgetState.hovered)
              ? 7
              : 5,
        ),
        radius: const Radius.circular(6),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged)
              ? palette.accent
              : palette.secondary.withValues(
                  alpha: states.contains(WidgetState.hovered) ? .68 : .38,
                ),
        ),
        trackColor: WidgetStatePropertyAll(
          palette.subtle.withValues(alpha: .08),
        ),
        trackBorderColor: const WidgetStatePropertyAll(Colors.transparent),
      );
}

class _DesktopFade extends PageTransitionsBuilder {
  const _DesktopFade();

  @override
  Duration get transitionDuration => DesignTokens.contentCrossfadeMotion;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.isFirst || MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
      child: child,
    );
  }
}

// Keep Cupertino's edge gesture detector mounted even with reduced motion.
class _MacTransition extends CupertinoPageTransitionsBuilder {
  const _MacTransition();

  @override
  Duration get transitionDuration => DesignTokens.contentCrossfadeMotion;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduce =
        MediaQuery.disableAnimationsOf(context) && !route.popGestureInProgress;
    return super.buildTransitions<T>(
      route,
      context,
      reduce ? kAlwaysCompleteAnimation : animation,
      reduce ? kAlwaysDismissedAnimation : secondaryAnimation,
      child,
    );
  }
}
