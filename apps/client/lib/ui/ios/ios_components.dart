import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Theme;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'ios_theme.dart';

/// Height reserved by the floating glass dock.
const double iosTabBarHeight = 56;

/// Distance of the floating dock's bottom edge from the physical screen edge.
///
/// Keeps the capsule close to the home indicator, matching the compact VidHub
/// style instead of leaving a large gap above the safe area.
double iosDockBottom(BuildContext context) {
  final inset = MediaQuery.paddingOf(context).bottom;
  return inset > 12 ? inset - 12 : 8;
}

/// Shared bottom inset for tab-root scroll views so the last item clears the
/// floating dock and the home indicator.
double iosBottomContentPadding(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + iosTabBarHeight + 24;

/// Frosted glass surface modeled after the iOS 26 liquid-glass material.
///
/// Uses a clipped [BackdropFilter] plus a translucent tint, hairline border
/// and soft shadow so it reads clearly over both artwork and page surfaces.
class IosGlassSurface extends StatelessWidget {
  const IosGlassSurface({
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.tint,
    this.borderColor,
    this.borderWidth = .7,
    this.blur = 26,
    this.shadow = true,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Color? tint;
  final Color? borderColor;
  final double borderWidth;
  final double blur;
  final bool shadow;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color =
        tint ?? const Color(0xFFFFFFFF).withValues(alpha: dark ? .12 : .58);
    final border =
        borderColor ??
        const Color(0xFFFFFFFF).withValues(alpha: dark ? .18 : .72);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: p.shadow.withValues(alpha: dark ? .28 : .10),
                  blurRadius: 24,
                  offset: Offset(0, dark ? 10 : 8),
                  spreadRadius: -8,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: borderRadius,
              border: Border.all(color: border, width: borderWidth),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Circular frosted-glass icon button used over hero artwork and page chrome.
class IosGlassIconButton extends StatelessWidget {
  const IosGlassIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.foregroundColor,
    this.tint,
    this.borderColor,
    this.size = 40,
    this.iconSize = 18,
    super.key,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final Color? foregroundColor;
  final Color? tint;
  final Color? borderColor;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: onPressed,
        child: IosGlassSurface(
          borderRadius: const BorderRadius.all(Radius.circular(999)),
          tint: tint,
          borderColor: borderColor,
          blur: 22,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: iconSize,
              color: foregroundColor ?? p.label,
            ),
          ),
        ),
      ),
    );
  }
}

SystemUiOverlayStyle iosStatusStyleFor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? SystemUiOverlayStyle.light
    : SystemUiOverlayStyle.dark;

class IosPageScaffold extends StatelessWidget {
  const IosPageScaffold({required this.child, this.statusStyle, super.key});

  final Widget child;
  final SystemUiOverlayStyle? statusStyle;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusStyle ?? iosStatusStyleFor(context),
      child: CupertinoPageScaffold(backgroundColor: p.background, child: child),
    );
  }
}

/// Large-title page header that scrolls with the page and respects the top
/// safe area. Used by every top-level iOS tab page.
class IosLargeTitleHeader extends StatelessWidget {
  const IosLargeTitleHeader({
    required this.title,
    this.subtitle,
    this.trailing,
    this.bottom,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: IosText.largeTitle(p)),
                    ),
                    if (subtitle case final subtitle?) ...[
                      const SizedBox(height: 4),
                      Text(subtitle, style: IosText.subhead(p)),
                    ],
                  ],
                ),
              ),
              if (trailing case final trailing?) ...[
                const SizedBox(width: 12),
                trailing,
              ],
            ],
          ),
          if (bottom case final bottom?) ...[
            const SizedBox(height: 14),
            bottom,
          ],
        ],
      ),
    );
  }
}

class IosCircleIconButton extends StatelessWidget {
  const IosCircleIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.size = 36,
    this.iconSize = 20,
    super.key,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: onPressed,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: backgroundColor ?? p.fill,
            shape: BoxShape.circle,
            border: borderColor == null
                ? null
                : Border.all(color: borderColor!, width: .7),
          ),
          child: Icon(icon, size: iconSize, color: foregroundColor ?? p.label),
        ),
      ),
    );
  }
}

class IosPrimaryButton extends StatelessWidget {
  const IosPrimaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: p.accent,
      disabledColor: p.accent.withValues(alpha: .35),
      borderRadius: BorderRadius.circular(14),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 18, color: p.onAccent),
            const SizedBox(width: 6),
          ],
          Text(label, style: IosText.button(p).copyWith(color: p.onAccent)),
        ],
      ),
    );
  }
}

class IosSecondaryButton extends StatelessWidget {
  const IosSecondaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      color: p.fill,
      disabledColor: p.fill.withValues(alpha: .4),
      borderRadius: BorderRadius.circular(14),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 18, color: p.label),
            const SizedBox(width: 6),
          ],
          Text(label, style: IosText.button(p)),
        ],
      ),
    );
  }
}

class IosInlineAction extends StatelessWidget {
  const IosInlineAction({
    required this.label,
    required this.onPressed,
    this.destructive = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      minimumSize: const Size(44, 44),
      onPressed: onPressed,
      child: Text(
        label,
        style: IosText.callout(
          p,
          color: destructive ? p.destructive : p.accent,
        ).copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

class IosSectionHeader extends StatelessWidget {
  const IosSectionHeader({required this.title, this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: IosText.title(p)),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

class IosCard extends StatelessWidget {
  const IosCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.semanticLabel,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.separator.withValues(alpha: .6), width: .6),
      ),
      child: child,
    );
    if (onTap == null) {
      return semanticLabel == null
          ? content
          : Semantics(label: semanticLabel, child: content);
    }
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class IosStatusChip extends StatelessWidget {
  const IosStatusChip({
    required this.label,
    required this.color,
    this.icon,
    super.key,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              height: 1.1,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

enum IosNoticeKind { info, error, warning, success }

class IosNotice extends StatelessWidget {
  const IosNotice({
    required this.message,
    this.kind = IosNoticeKind.info,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String message;
  final IosNoticeKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final (color, icon) = switch (kind) {
      IosNoticeKind.info => (p.accent, CupertinoIcons.info_circle),
      IosNoticeKind.error => (
        p.destructive,
        CupertinoIcons.exclamationmark_circle,
      ),
      IosNoticeKind.warning => (
        p.warning,
        CupertinoIcons.exclamationmark_triangle,
      ),
      IosNoticeKind.success => (p.success, CupertinoIcons.checkmark_circle),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: .26), width: .6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: IosText.footnote(p, color: p.label)),
          ),
          if (actionLabel case final actionLabel?)
            IosInlineAction(label: actionLabel, onPressed: onAction),
        ],
      ),
    );
  }
}

class IosEmptyState extends StatelessWidget {
  const IosEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Icon(icon, size: 38, color: p.accent),
          ),
          const SizedBox(height: 20),
          Text(title, textAlign: TextAlign.center, style: IosText.title(p)),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: IosText.subhead(p)),
          if (actionLabel case final actionLabel?) ...[
            const SizedBox(height: 22),
            IosPrimaryButton(
              label: actionLabel,
              icon: actionIcon,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class IosLoadingState extends StatelessWidget {
  const IosLoadingState({this.label, super.key});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CupertinoActivityIndicator(radius: 12),
          if (label case final label?) ...[
            const SizedBox(height: 12),
            Text(label, style: IosText.footnote(p)),
          ],
        ],
      ),
    );
  }
}

/// Rounded translucent panel used by iOS modal sheets. Blur is limited to the
/// sheet chrome; sheet content remains opaque and readable.
class IosBottomSheetPanel extends StatelessWidget {
  const IosBottomSheetPanel({
    required this.title,
    required this.child,
    this.subtitle,
    this.maxHeightFactor = .84,
    this.headerTrailing,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final double maxHeightFactor;
  final Widget? headerTrailing;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * maxHeightFactor;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [
              BoxShadow(
                color: p.shadow.withValues(alpha: .22),
                blurRadius: 22,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 6),
                Center(
                  child: Container(
                    width: 34,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.tertiaryLabel.withValues(alpha: .5),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 11, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: IosText.headline(p)
                                    .copyWith(fontSize: 17, height: 1.2),
                              ),
                            ),
                            if (subtitle case final subtitle?) ...[
                              const SizedBox(height: 2),
                              Text(subtitle, style: IosText.footnote(p)),
                            ],
                          ],
                        ),
                      ),
                      ?headerTrailing,
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                    child: child,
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

class IosBlurBar extends StatelessWidget {
  const IosBlurBar({required this.child, this.borderTop = true, super.key});

  final Widget child;
  final bool borderTop;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.chrome.withValues(alpha: .86),
            border: borderTop
                ? Border(
                    top: BorderSide(
                      color: p.separator.withValues(alpha: .8),
                      width: .5,
                    ),
                  )
                : null,
          ),
          child: child,
        ),
      ),
    );
  }
}
