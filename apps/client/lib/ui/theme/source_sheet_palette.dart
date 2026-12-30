import 'package:flutter/material.dart';

import '../widgets/app_sheet.dart';
import 'app_palette.dart';

/// Adapter for existing sheet roles, including the animated desktop theme.
class SourceSheetPalette {
  SourceSheetPalette(this.dark)
    : _colors = dark ? const AppPalette.dark() : const AppPalette.light();

  SourceSheetPalette.of(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark,
      _colors = context.appPalette;

  final bool dark;
  final AppPalette _colors;
  Color get accent => _colors.accent;
  Color get onAccent => _colors.onAccent;
  Color get selectedTint => accent;
  Color get text => _colors.title;
  Color get secondary => _colors.secondary;
  Color get page => _colors.page;
  Color get card => _colors.surface;
  Color get staticSurface => card;
  Color get cleanPanelFill => card;
  Color get border => _colors.border;
  Color get outline => border;
  Color get shadow => _colors.shadow;
  Color get control => _colors.control;
  Color get iconChip => _colors.selected;
  Color get activePill => _colors.selected;
  Color get activePillText => accent;
  Color get idlePillText => secondary;
  Color get menuText => text;
  Color get hoverPill => _colors.hoverFill;
  Color get panelBorder => border;
  Color get pointer => _colors.hoverFill;
  Color get solar => _colors.selected;
  LinearGradient get prominentGradient => _colors.prominentGradient;
  AppSheetSectionColors get section => AppSheetSectionColors(
    card: card,
    border: border,
    shadow: shadow,
    iconChip: iconChip,
    iconGlyph: accent,
  );
}
