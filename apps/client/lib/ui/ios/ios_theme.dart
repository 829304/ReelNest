import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// Warm VidHub-inspired palette with Apple system semantics.
///
/// iOS-only tokens live here; desktop [AppPalette] remains untouched. Shared
/// source dialogs still rely on brightness-based palettes, and [AppPalette] is
/// kept in the theme extensions so any shared widget keeps rendering safely.
@immutable
class IosPalette extends ThemeExtension<IosPalette> {
  const IosPalette({
    required this.background,
    required this.card,
    required this.fill,
    required this.separator,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.destructive,
    required this.success,
    required this.warning,
    required this.chrome,
    required this.shadow,
  });

  const IosPalette.light()
    : background = const Color(0xFFF6F1E8),
      card = const Color(0xFFFFFDF9),
      fill = const Color(0xFFEEE6D9),
      separator = const Color(0xFFDFD4C3),
      label = const Color(0xFF211A12),
      secondaryLabel = const Color(0xFF756A5C),
      tertiaryLabel = const Color(0xFF978B7B),
      accent = const Color(0xFF966013),
      accentSoft = const Color(0xFFF6E5C7),
      onAccent = const Color(0xFFFFFFFF),
      destructive = const Color(0xFFC43C3C),
      success = const Color(0xFF2C7A4B),
      warning = const Color(0xFF9A650B),
      chrome = const Color(0xFFFBF7F0),
      shadow = const Color(0xFF1E1207);

  const IosPalette.dark()
    : background = const Color(0xFF0D0A07),
      card = const Color(0xFF1A1510),
      fill = const Color(0xFF272019),
      separator = const Color(0xFF342A20),
      label = const Color(0xFFF7EFE2),
      secondaryLabel = const Color(0xFFB5A693),
      tertiaryLabel = const Color(0xFF7C6F5F),
      accent = const Color(0xFFE3A84B),
      accentSoft = const Color(0xFF3A2B16),
      onAccent = const Color(0xFF1D1408),
      destructive = const Color(0xFFFF6B62),
      success = const Color(0xFF4CC38A),
      warning = const Color(0xFFF2B24C),
      chrome = const Color(0xFF120F0B),
      shadow = const Color(0xFF000000);

  static IosPalette of(BuildContext context) =>
      Theme.of(context).extension<IosPalette>() ??
      (Theme.of(context).brightness == Brightness.dark
          ? const IosPalette.dark()
          : const IosPalette.light());

  final Color background;
  final Color card;
  final Color fill;
  final Color separator;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color destructive;
  final Color success;
  final Color warning;
  final Color chrome;
  final Color shadow;

  @override
  IosPalette copyWith({
    Color? background,
    Color? card,
    Color? fill,
    Color? separator,
    Color? label,
    Color? secondaryLabel,
    Color? tertiaryLabel,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? destructive,
    Color? success,
    Color? warning,
    Color? chrome,
    Color? shadow,
  }) => IosPalette(
    background: background ?? this.background,
    card: card ?? this.card,
    fill: fill ?? this.fill,
    separator: separator ?? this.separator,
    label: label ?? this.label,
    secondaryLabel: secondaryLabel ?? this.secondaryLabel,
    tertiaryLabel: tertiaryLabel ?? this.tertiaryLabel,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    onAccent: onAccent ?? this.onAccent,
    destructive: destructive ?? this.destructive,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    chrome: chrome ?? this.chrome,
    shadow: shadow ?? this.shadow,
  );

  @override
  IosPalette lerp(covariant IosPalette? other, double t) {
    if (other == null) return this;
    return IosPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      fill: Color.lerp(fill, other.fill, t)!,
      separator: Color.lerp(separator, other.separator, t)!,
      label: Color.lerp(label, other.label, t)!,
      secondaryLabel: Color.lerp(secondaryLabel, other.secondaryLabel, t)!,
      tertiaryLabel: Color.lerp(tertiaryLabel, other.tertiaryLabel, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      chrome: Color.lerp(chrome, other.chrome, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}

/// iOS typography scale. Sizes are points; system text scaling still applies
/// through [Text] because no fixed textScaler is supplied.
abstract final class IosText {
  static TextStyle largeTitle(IosPalette p) => TextStyle(
    color: p.label,
    fontSize: 34,
    height: 1.12,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
  );

  static TextStyle title(IosPalette p) => TextStyle(
    color: p.label,
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
  );

  static TextStyle headline(IosPalette p) => TextStyle(
    color: p.label,
    fontSize: 17,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );

  static TextStyle body(IosPalette p, {Color? color}) => TextStyle(
    color: color ?? p.label,
    fontSize: 16,
    height: 1.38,
    fontWeight: FontWeight.w400,
  );

  static TextStyle callout(IosPalette p, {Color? color}) => TextStyle(
    color: color ?? p.label,
    fontSize: 15,
    height: 1.34,
    fontWeight: FontWeight.w400,
  );

  static TextStyle subhead(IosPalette p, {Color? color}) => TextStyle(
    color: color ?? p.secondaryLabel,
    fontSize: 14,
    height: 1.34,
    fontWeight: FontWeight.w400,
  );

  static TextStyle footnote(IosPalette p, {Color? color}) => TextStyle(
    color: color ?? p.secondaryLabel,
    fontSize: 13,
    height: 1.3,
    fontWeight: FontWeight.w400,
  );

  static TextStyle caption(IosPalette p, {Color? color}) => TextStyle(
    color: color ?? p.secondaryLabel,
    fontSize: 12,
    height: 1.25,
    fontWeight: FontWeight.w500,
  );

  static TextStyle tabLabel(IosPalette p) => TextStyle(
    fontSize: 10.5,
    height: 1.1,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );

  static TextStyle button(IosPalette p) =>
      TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600);
}

abstract final class IosTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final palette = isLight
        ? const IosPalette.light()
        : const IosPalette.dark();
    final desktopPalette = isLight
        ? const AppPalette.light()
        : const AppPalette.dark();
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ).copyWith(
          primary: palette.accent,
          onPrimary: palette.onAccent,
          surface: palette.card,
          onSurface: palette.label,
          onSurfaceVariant: palette.secondaryLabel,
          outline: palette.separator,
          outlineVariant: palette.separator,
          error: palette.destructive,
          onError: Colors.white,
        );
    final baseText = TextTheme(
      headlineLarge: IosText.largeTitle(palette),
      headlineMedium: IosText.title(palette),
      titleLarge: IosText.headline(palette),
      titleMedium: IosText.headline(palette),
      bodyLarge: IosText.body(palette),
      bodyMedium: IosText.callout(palette),
      bodySmall: IosText.footnote(palette),
      labelLarge: IosText.button(palette),
      labelMedium: IosText.caption(palette),
      labelSmall: IosText.tabLabel(palette)
          .copyWith(color: palette.secondaryLabel),
    );
    return ThemeData(
      useMaterial3: true,
      platform: TargetPlatform.iOS,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      extensions: [palette, desktopPalette],
      textTheme: baseText,
      iconTheme: IconThemeData(color: palette.secondaryLabel, size: 20),
      dividerTheme: DividerThemeData(
        color: palette.separator,
        thickness: 0.5,
        space: 0.5,
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      dividerColor: palette.separator,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const CupertinoPageTransitionsBuilder(),
        },
      ),
      cupertinoOverrideTheme: cupertinoTheme(
        brightness,
        palette: palette,
      ).noDefault(),
    );
  }

  static CupertinoThemeData cupertinoTheme(
    Brightness brightness, {
    IosPalette? palette,
  }) {
    final p =
        palette ??
        (brightness == Brightness.light
            ? const IosPalette.light()
            : const IosPalette.dark());
    return CupertinoThemeData(
      brightness: brightness,
      primaryColor: p.accent,
      primaryContrastingColor: p.onAccent,
      barBackgroundColor: p.chrome,
      scaffoldBackgroundColor: p.background,
      textTheme: CupertinoTextThemeData(
        primaryColor: p.label,
        textStyle: IosText.body(p),
        actionTextStyle: IosText.callout(
          p,
          color: p.accent,
        ).copyWith(fontWeight: FontWeight.w500),
        navTitleTextStyle: IosText.headline(p),
        navLargeTitleTextStyle: IosText.largeTitle(p),
        navActionTextStyle: IosText.callout(
          p,
          color: p.accent,
        ).copyWith(fontWeight: FontWeight.w500),
      ),
    );
  }
}
