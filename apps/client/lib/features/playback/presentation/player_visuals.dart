import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/theme/app_palette.dart';

String formatPlayerRate(double value) =>
    '${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

final playerAccent = const AppPalette.dark().accent;

/// PlayerView.swift VideoControlPalette. Missing artwork resolves to dark
/// content; poster luminance below .46 resolves to light content.
class PlayerPalette {
  const PlayerPalette({this.lightContent = false});
  final bool lightContent;
  Color get accent => lightContent ? playerAccent : const Color(0xff925311);
  Color get primary => (lightContent ? Colors.white : Colors.black).withValues(
    alpha: lightContent ? .95 : .82,
  );
  Color get secondary => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .72 : .58);
  Color get subdued => (lightContent ? Colors.white : Colors.black).withValues(
    alpha: lightContent ? .48 : .38,
  );
  Color get rowFill => (lightContent ? Colors.white : Colors.black).withValues(
    alpha: lightContent ? .045 : .040,
  );
  Color get selectedFill =>
      (accent).withValues(alpha: lightContent ? .16 : .10);
  Color get rowStroke => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .065 : .075);
  Color get selectedStroke =>
      (accent).withValues(alpha: lightContent ? .18 : .16);
  Color get choiceFill => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .12 : .07);
  Color get choiceSelectedFill => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .82 : .72);
  Color get choiceForeground => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .76 : .66);
  Color get choiceSelectedForeground =>
      (lightContent ? Colors.black : Colors.white).withValues(
        alpha: lightContent ? .78 : .94,
      );
  Color get controlKnob =>
      lightContent ? Colors.white : Colors.black.withValues(alpha: .82);
  Color get trackBase => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .18 : .16);
  Color get trackProgress => (lightContent ? Colors.white : Colors.black)
      .withValues(alpha: lightContent ? .82 : .68);
  Color get divider => (lightContent ? Colors.white : Colors.black).withValues(
    alpha: lightContent ? .14 : .12,
  );
  Color get shadow => Colors.black.withValues(alpha: lightContent ? .42 : .10);
  List<Color> get barFill => lightContent
      ? [
          Colors.white.withValues(alpha: .24),
          Colors.white.withValues(alpha: .20),
        ]
      : [
          Colors.white.withValues(alpha: .68),
          Colors.white.withValues(alpha: .60),
        ];
  List<Color> get popoverFill => lightContent
      ? [const Color(0xEE29241F), const Color(0xF415120F)]
      : [
          Colors.white.withValues(alpha: .78),
          Colors.white.withValues(alpha: .68),
        ];
  List<Color> get border => lightContent
      ? [
          Colors.white.withValues(alpha: .22),
          Colors.white.withValues(alpha: .08),
        ]
      : [
          Colors.white.withValues(alpha: .72),
          Colors.black.withValues(alpha: .16),
        ];
  Color get opaqueBase => lightContent
      ? const Color(0xFF14110F)
      : const Color.fromRGBO(240, 242, 245, 1);

  static Future<PlayerPalette> forPoster(String? path) async {
    if (path == null) return const PlayerPalette();
    ui.Codec? codec;
    ui.Image? image;
    try {
      final file = File(path);
      if (await file.length() > 20 * 1024 * 1024) return const PlayerPalette();
      codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: 36,
        targetHeight: 36,
      );
      image = (await codec.getNextFrame()).image;
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) return const PlayerPalette();
      var total = 0.0, count = 0;
      final samples = (image.width * image.height).clamp(0, 72);
      for (var i = 0; i < samples; i++) {
        final x = (i * 37) % image.width, y = (i * 53) % image.height;
        final at = (y * image.width + x) * 4;
        if (bytes.getUint8(at + 3) / 255 <= .08) continue;
        total +=
            (.2126 * bytes.getUint8(at) +
                .7152 * bytes.getUint8(at + 1) +
                .0722 * bytes.getUint8(at + 2)) /
            255;
        count++;
      }
      return PlayerPalette(lightContent: count > 0 && total / count < .46);
    } catch (_) {
      return const PlayerPalette();
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}

const playerTooltipTheme = TooltipThemeData(
  waitDuration: Duration(milliseconds: 350),
  showDuration: Duration(milliseconds: 1600),
  preferBelow: false,
  verticalOffset: 10,
  padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
  textStyle: TextStyle(
    color: Color(0xF2FFFFFF),
    fontSize: 11,
    fontWeight: FontWeight.w600,
  ),
  decoration: BoxDecoration(
    color: Color(0xF225211E),
    borderRadius: BorderRadius.all(Radius.circular(8)),
    border: Border.fromBorderSide(BorderSide(color: Color(0x29FFFFFF))),
    boxShadow: [
      BoxShadow(
        color: Color(0x52000000),
        blurRadius: 12,
        spreadRadius: -3,
        offset: Offset(0, 5),
      ),
    ],
  ),
);

/// Keeps nested player menus, tooltips and controls on the same dark material
/// as the playback dock. This local theme is intentionally not applied to the
/// rest of the app.
ThemeData playerOverlayThemeData(ThemeData base) => base.copyWith(
  colorScheme: base.colorScheme.copyWith(
    surface: const Color(0xFF24201D),
    onSurface: const Color(0xF2FFFFFF),
  ),
  dividerColor: const Color(0x24FFFFFF),
  tooltipTheme: playerTooltipTheme,
  sliderTheme: base.sliderTheme.copyWith(
    activeTrackColor: playerAccent,
    thumbColor: Colors.white,
    inactiveTrackColor: Colors.white24,
    trackHeight: 5,
    overlayColor: playerAccent.withValues(alpha: .13),
  ),
  popupMenuTheme: PopupMenuThemeData(
    color: const Color(0xFF24201D),
    surfaceTintColor: Colors.transparent,
    elevation: 12,
    textStyle: base.textTheme.bodyMedium?.copyWith(
      color: const Color(0xE8FFFFFF),
      fontSize: 13,
    ),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: const BorderSide(color: Color(0x29FFFFFF), width: .8),
    ),
  ),
);

enum PlayerInlineNoticeKind { information, warning, error }

/// Compact notice surface shared by player settings and transient popovers.
/// It deliberately stays inside the current panel so errors remain visible
/// without introducing another window or a bright Material banner.
class PlayerInlineNotice extends StatelessWidget {
  const PlayerInlineNotice({
    required this.message,
    required this.palette,
    this.kind = PlayerInlineNoticeKind.error,
    super.key,
  });

  final String message;
  final PlayerPalette palette;
  final PlayerInlineNoticeKind kind;

  @override
  Widget build(BuildContext context) {
    final accent = switch (kind) {
      PlayerInlineNoticeKind.information => const Color(0xFF7CB7FF),
      PlayerInlineNoticeKind.warning => const Color(0xFFFFC66D),
      PlayerInlineNoticeKind.error => const Color(0xFFFF8E8E),
    };
    final icon = switch (kind) {
      PlayerInlineNoticeKind.information => Icons.info_outline_rounded,
      PlayerInlineNoticeKind.warning => Icons.warning_amber_rounded,
      PlayerInlineNoticeKind.error => Icons.error_outline_rounded,
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: accent.withValues(alpha: .23), width: .8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 14, color: accent.withValues(alpha: .9)),
            ),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  height: 1.35,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: palette.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared player panel material translated from PlayerView.swift.
///
/// Large and scrollable panels stay opaque so a continuously redrawn video
/// surface is not sampled for blur on every frame. Small transient surfaces
/// may opt into [liveMaterial].
class PlayerPanelSurface extends StatelessWidget {
  const PlayerPanelSurface({
    required this.palette,
    required this.child,
    this.radius = 21,
    this.liveMaterial = false,
    this.shadowRadius = 9,
    this.shadowOffset = const Offset(0, 4),
    super.key,
  });

  final PlayerPalette palette;
  final Widget child;
  final double radius;
  final bool liveMaterial;
  final double shadowRadius;
  final Offset shadowOffset;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final background = DecoratedBox(
      decoration: BoxDecoration(
        color: liveMaterial ? null : palette.opaqueBase,
        gradient: LinearGradient(
          colors: liveMaterial
              ? [
                  palette.opaqueBase.withValues(
                    alpha: palette.lightContent ? .72 : .91,
                  ),
                  palette.opaqueBase.withValues(
                    alpha: palette.lightContent ? .84 : .95,
                  ),
                ]
              : palette.popoverFill,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: borderRadius,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: shadowRadius,
            offset: shadowOffset,
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: .07),
            blurRadius: 1,
            offset: const Offset(0, -.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          children: [
            Positioned.fill(
              child: liveMaterial
                  ? BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: background,
                    )
                  : background,
            ),
            child,
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  foregroundPainter: PlayerGradientBorderPainter(
                    start: palette.border.first,
                    end: palette.border.last,
                    radius: radius,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared hierarchy for track menus, chapters and player preferences.
class PlayerPanelHeading extends StatelessWidget {
  const PlayerPanelHeading({
    required this.palette,
    required this.title,
    this.subtitle,
    this.trailing,
    super.key,
  });
  final PlayerPalette palette;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 1, 3, 5),
    child: Row(
      spacing: 10,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.primary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(color: palette.secondary, fontSize: 12),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class PlayerPanelClose extends StatelessWidget {
  const PlayerPanelClose({
    required this.palette,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });
  final PlayerPalette palette;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: palette.choiceFill,
      foregroundColor: palette.primary,
      minimumSize: const Size.square(34),
    ),
    icon: const Icon(Icons.close_rounded, size: 18),
  );
}

/// A short entrance transition that leaves route dismissal immediate. Player
/// popovers must disappear on the first Escape key event, matching the
/// original window-level shortcut behavior.
class PlayerPanelEntrance extends StatelessWidget {
  const PlayerPanelEntrance({
    required this.child,
    this.fromRight = false,
    super.key,
  });

  final bool fromRight;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: disableAnimations == true
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: fromRight
              ? Offset((1 - value) * 32, 0)
              : Offset(0, (1 - value) * 5),
          child: child,
        ),
      ),
    );
  }
}

Future<bool?> showPlayerDecisionDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String secondaryLabel,
  required String primaryLabel,
  required PlayerPalette palette,
  bool destructive = false,
}) => showGeneralDialog<bool>(
  context: context,
  barrierDismissible: true,
  barrierLabel: '关闭确认',
  barrierColor: Colors.black.withValues(alpha: .46),
  transitionDuration: const Duration(milliseconds: 160),
  pageBuilder: (context, _, _) => Theme(
    data: playerOverlayThemeData(Theme.of(context)),
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: PlayerDecisionDialog(
            title: title,
            message: message,
            secondaryLabel: secondaryLabel,
            primaryLabel: primaryLabel,
            palette: palette,
            destructive: destructive,
          ),
        ),
      ),
    ),
  ),
  transitionBuilder: (context, animation, _, child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: .975, end: 1).animate(curved),
        child: child,
      ),
    );
  },
);

/// Compact confirmation chrome for player-only decisions. It avoids the
/// default Material alert surface while keeping the safe action focused.
class PlayerDecisionDialog extends StatelessWidget {
  const PlayerDecisionDialog({
    required this.title,
    required this.message,
    required this.secondaryLabel,
    required this.primaryLabel,
    required this.palette,
    this.destructive = false,
    super.key,
  });

  final String title;
  final String message;
  final String secondaryLabel;
  final String primaryLabel;
  final PlayerPalette palette;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 32)
        .clamp(0, 430)
        .toDouble();
    final danger = const Color(0xFFFF8E8E);
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        key: const ValueKey('player-decision-dialog'),
        width: width,
        child: PlayerPanelSurface(
          palette: palette,
          radius: 20,
          shadowRadius: 26,
          shadowOffset: const Offset(0, 12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 19, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: danger.withValues(alpha: .11),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: danger.withValues(alpha: .22),
                          width: .8,
                        ),
                      ),
                      child: Icon(
                        Icons.sync_problem_rounded,
                        size: 19,
                        color: danger,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 5,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: palette.primary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            message,
                            style: TextStyle(
                              color: palette.secondary,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 9,
                  children: [
                    TextButton(
                      key: const ValueKey('player-decision-secondary'),
                      autofocus: true,
                      onPressed: () => Navigator.pop(context, false),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        foregroundColor: palette.primary,
                        backgroundColor: palette.choiceFill,
                        side: BorderSide(color: palette.rowStroke, width: .8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(secondaryLabel),
                    ),
                    FilledButton(
                      key: const ValueKey('player-decision-primary'),
                      onPressed: () => Navigator.pop(context, true),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        backgroundColor: destructive
                            ? const Color(0xFFD84A4A)
                            : palette.choiceSelectedFill,
                        foregroundColor: destructive
                            ? Colors.white
                            : palette.choiceSelectedForeground,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(primaryLabel),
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

/// Circular/capsule player control with explicit hover, focus and selected
/// states. The selected state is used while a related popover is open.
class PlayerControlSurface extends StatefulWidget {
  const PlayerControlSurface({
    required this.palette,
    required this.enabled,
    required this.child,
    this.selected = false,
    this.chrome = false,
    this.capsule = false,
    this.danger = false,
    super.key,
  });

  final PlayerPalette palette;
  final bool enabled;
  final bool selected;
  final bool chrome;
  final bool capsule;
  final bool danger;
  final Widget child;

  @override
  State<PlayerControlSurface> createState() => _PlayerControlSurfaceState();
}

class _PlayerControlSurfaceState extends State<PlayerControlSurface> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = widget.enabled && (_hovered || _focused);
    final base = widget.chrome
        ? const [Color(0x8A202329), Color(0x66121519)]
        : widget.selected
        ? [widget.palette.selectedFill, widget.palette.choiceFill]
        : widget.palette.barFill;
    final overlay = widget.danger && highlighted
        ? const Color(0xFFD84A4A).withValues(alpha: .34)
        : (widget.chrome ? Colors.white : widget.palette.primary).withValues(
            alpha: highlighted ? .09 : 0,
          );
    final colors = base
        .map((color) => Color.alphaBlend(overlay, color))
        .toList(growable: false);
    final border = widget.danger && highlighted
        ? const Color(0xFFFF8A8A).withValues(alpha: .54)
        : widget.selected
        ? widget.palette.primary.withValues(alpha: .42)
        : widget.chrome
        ? Colors.white.withValues(alpha: highlighted ? .30 : .19)
        : highlighted
        ? widget.palette.primary.withValues(alpha: .28)
        : widget.palette.border.first;
    final radius = BorderRadius.circular(widget.capsule ? 15 : 999);
    final scale = widget.selected ? 1.035 : (highlighted ? 1.018 : 1.0);
    return Focus(
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: widget.enabled ? (_) => setState(() => _hovered = true) : null,
        onExit: widget.enabled ? (_) => setState(() => _hovered = false) : null,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: widget.enabled ? 1 : .46,
            duration: const Duration(milliseconds: 140),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: colors,
                ),
                borderRadius: radius,
                border: Border.all(
                  color: border,
                  width: widget.selected || _focused ? 1.1 : .85,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.chrome
                        ? Colors.black.withValues(alpha: .28)
                        : widget.palette.shadow,
                    blurRadius: widget.selected ? 5 : (highlighted ? 4 : 2),
                    offset: Offset(0, widget.selected || highlighted ? 2 : 1),
                  ),
                ],
              ),
              child: ClipRRect(borderRadius: radius, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable row material for player popovers and context menus. It keeps the
/// hover/focus transition on the static row background instead of relying on
/// an ancestor Material hidden below the panel fill.
class PlayerMenuRowSurface extends StatefulWidget {
  const PlayerMenuRowSurface({
    required this.palette,
    required this.child,
    this.onTap,
    this.selected = false,
    this.enabled = true,
    this.radius = 12,
    this.minHeight = 36,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.fill,
    this.stroke,
    super.key,
  });

  final PlayerPalette palette;
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final bool enabled;
  final double radius;
  final double minHeight;
  final EdgeInsetsGeometry padding;
  final Color? fill;
  final Color? stroke;

  @override
  State<PlayerMenuRowSurface> createState() => _PlayerMenuRowSurfaceState();
}

class _PlayerMenuRowSurfaceState extends State<PlayerMenuRowSurface> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final interactive = widget.enabled && widget.onTap != null;
    final highlighted = interactive && (_hovered || _focused);
    final baseFill = widget.selected
        ? widget.palette.selectedFill
        : widget.fill ?? widget.palette.rowFill;
    final fill = highlighted
        ? Color.alphaBlend(
            widget.palette.primary.withValues(alpha: .07),
            baseFill,
          )
        : baseFill;
    final stroke = widget.selected
        ? widget.palette.selectedStroke
        : highlighted
        ? widget.palette.primary.withValues(alpha: .18)
        : widget.stroke ?? widget.palette.rowStroke;
    final borderRadius = BorderRadius.circular(widget.radius);
    return Focus(
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: MouseRegion(
        cursor: interactive
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
        onExit: interactive ? (_) => setState(() => _hovered = false) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          constraints: BoxConstraints(minHeight: widget.minHeight),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: borderRadius,
            border: Border.all(
              color: stroke,
              width: widget.selected || _focused ? .9 : .7,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: interactive ? widget.onTap : null,
              borderRadius: borderRadius,
              overlayColor: WidgetStatePropertyAll(
                widget.palette.primary.withValues(alpha: .045),
              ),
              child: Padding(padding: widget.padding, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerGradientBorderPainter extends CustomPainter {
  const PlayerGradientBorderPainter({
    required this.start,
    required this.end,
    required this.radius,
  });

  final Color start;
  final Color end;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    const width = .9;
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [start, end],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(PlayerGradientBorderPainter oldDelegate) =>
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.radius != radius;
}

/// Named for original SF Symbols. Cross-platform vector outlines are kept
/// separate from layout; their macOS pixel comparison remains an acceptance item.
enum PlayerSymbol {
  subtitle,
  audio,
  speaker,
  muted,
  device,
  timer,
  minus,
  plus,
  reset,
  check,
  circle,
  episodes,
  settings,
  quality,
  bookmark,
}

class PlayerSymbolIcon extends StatelessWidget {
  const PlayerSymbolIcon(
    this.symbol, {
    required this.color,
    this.size = 17,
    super.key,
  });
  final PlayerSymbol symbol;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _SymbolPainter(symbol, color)),
  );
}

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.symbol, this.color);
  final PlayerSymbol symbol;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (symbol) {
      case PlayerSymbol.quality:
        path.addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2, 2, 20, 20),
            const Radius.circular(4),
          ),
        );
        path.moveTo(6, 8);
        path.lineTo(8, 8);
        path.moveTo(13, 8);
        path.lineTo(18, 8);
        path.addOval(const Rect.fromLTWH(8, 6, 4, 4));
        path.moveTo(6, 16);
        path.lineTo(12, 16);
        path.moveTo(17, 16);
        path.lineTo(18, 16);
        path.addOval(const Rect.fromLTWH(13, 14, 4, 4));
      case PlayerSymbol.episodes:
        for (final y in [5.0, 12.0, 19.0]) {
          path.moveTo(3, y);
          path.lineTo(15, y);
        }
        path.moveTo(18, 8);
        path.lineTo(23, 12);
        path.lineTo(18, 16);
        path.close();
      case PlayerSymbol.settings:
        path.addOval(const Rect.fromLTWH(5, 5, 14, 14));
        path.addOval(const Rect.fromLTWH(9, 9, 6, 6));
        for (var i = 0; i < 8; i++) {
          canvas.save();
          canvas.translate(12, 12);
          canvas.rotate(i * 3.141592653589793 / 4);
          canvas.drawLine(const Offset(0, -9), const Offset(0, -11), pen);
          canvas.restore();
        }
      case PlayerSymbol.subtitle:
        path.addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2, 4, 20, 15),
            const Radius.circular(3),
          ),
        );
        path.moveTo(6, 19);
        path.lineTo(6, 22);
        path.lineTo(10, 19);
        for (final x in [6.0, 13.0]) {
          path.moveTo(x + 4, 9);
          path.lineTo(x, 9);
          path.lineTo(x, 14);
          path.lineTo(x + 4, 14);
        }
      case PlayerSymbol.bookmark:
        path.moveTo(6, 3);
        path.lineTo(18, 3);
        path.lineTo(18, 21);
        path.lineTo(12, 17);
        path.lineTo(6, 21);
        path.close();
      case PlayerSymbol.audio:
        path.addOval(const Rect.fromLTWH(1, 1, 22, 22));
        for (final pair in [
          (6.0, 3.0),
          (9.0, 6.0),
          (12.0, 8.0),
          (15.0, 5.0),
          (18.0, 2.0),
        ]) {
          path.moveTo(pair.$1, 12 - pair.$2 / 2);
          path.lineTo(pair.$1, 12 + pair.$2 / 2);
        }
      case PlayerSymbol.speaker:
      case PlayerSymbol.muted:
        path.moveTo(3, 9);
        path.lineTo(7, 9);
        path.lineTo(12, 5);
        path.lineTo(12, 19);
        path.lineTo(7, 15);
        path.lineTo(3, 15);
        path.close();
        if (symbol == PlayerSymbol.muted) {
          path.moveTo(16, 9);
          path.lineTo(22, 15);
          path.moveTo(22, 9);
          path.lineTo(16, 15);
        } else {
          path.moveTo(16, 8);
          path.quadraticBezierTo(21, 12, 16, 16);
          path.moveTo(19, 5);
          path.quadraticBezierTo(26, 12, 19, 19);
        }
      case PlayerSymbol.device:
        path.addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 2, 14, 20),
            const Radius.circular(2),
          ),
        );
        path.addOval(const Rect.fromLTWH(9, 5, 6, 6));
        path.addOval(const Rect.fromLTWH(8, 13, 8, 7));
      case PlayerSymbol.timer:
        path.addOval(const Rect.fromLTWH(3, 4, 18, 18));
        path.moveTo(9, 1);
        path.lineTo(15, 1);
        path.moveTo(12, 1);
        path.lineTo(12, 4);
        path.moveTo(12, 8);
        path.lineTo(12, 13);
        path.lineTo(16, 13);
      case PlayerSymbol.minus:
      case PlayerSymbol.plus:
        path.moveTo(5, 12);
        path.lineTo(19, 12);
        if (symbol == PlayerSymbol.plus) {
          path.moveTo(12, 5);
          path.lineTo(12, 19);
        }
      case PlayerSymbol.reset:
        path.moveTo(5, 7);
        path.cubicTo(16, -2, 28, 16, 15, 21);
        path.cubicTo(7, 24, 2, 16, 4, 12);
        path.moveTo(5, 2);
        path.lineTo(5, 7);
        path.lineTo(10, 7);
      case PlayerSymbol.check:
      case PlayerSymbol.circle:
        path.addOval(const Rect.fromLTWH(2, 2, 20, 20));
        if (symbol == PlayerSymbol.check) {
          canvas.drawCircle(const Offset(12, 12), 10, Paint()..color = color);
          pen.color = color.computeLuminance() > .5
              ? Colors.black
              : Colors.white;
          path.reset();
          path.moveTo(7, 12);
          path.lineTo(10.5, 15.5);
          path.lineTo(17, 8.5);
        }
    }
    canvas.drawPath(path, pen);
  }

  @override
  bool shouldRepaint(_SymbolPainter old) =>
      symbol != old.symbol || color != old.color;
}
