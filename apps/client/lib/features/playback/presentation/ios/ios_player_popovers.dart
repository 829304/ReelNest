import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, showGeneralDialog;

import '../../../../player/video_display_settings_engine.dart';
import '../../application/playback_session.dart';
import '../../domain/playback_marker.dart';
import '../../domain/video_display_settings.dart';
import 'ios_player_panels.dart';

/// Shared visual tokens for the anchored iOS playback popovers.
const _popoverCard = Color(0xE04A4445);
const _popoverBorder = Color(0x33FFFFFF);
const _popoverRadius = 20.0;
const _popoverDivider = Color(0x1FFFFFFF);

enum IosPopoverPlacement { below, above }

String formatIosPopoverTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 359999);
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = seconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = rest.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

String _chapterRange(PlaybackMarker chapter, Duration duration) {
  final end = chapter.end ?? duration;
  if (end <= chapter.start) return formatIosPopoverTime(chapter.start);
  return '${formatIosPopoverTime(chapter.start)} - ${formatIosPopoverTime(end)}';
}

Future<T?> showIosAnchoredPopover<T>({
  required BuildContext context,
  required GlobalKey anchorKey,
  required String title,
  required Key popoverKey,
  required WidgetBuilder builder,
  double maxWidth = 352,
  double maxHeight = 440,
  IosPopoverPlacement placement = IosPopoverPlacement.below,
}) async {
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  final anchor = box.localToGlobal(Offset.zero) & box.size;
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭弹层',
    barrierColor: const Color(0x26000000),
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 170),
    pageBuilder: (dialogContext, animation, secondaryAnimation) =>
        _IosAnchoredPopoverLayout(
          anchor: anchor,
          title: title,
          popoverKey: popoverKey,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
          placement: placement,
          builder: builder,
        ),
    transitionBuilder: (context, animation, secondary, child) => FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: reduceMotion ? Curves.linear : Curves.easeOut,
      ),
      child: child,
    ),
  );
}

class _IosAnchoredPopoverLayout extends StatelessWidget {
  const _IosAnchoredPopoverLayout({
    required this.anchor,
    required this.title,
    required this.popoverKey,
    required this.maxWidth,
    required this.maxHeight,
    required this.placement,
    required this.builder,
  });

  final Rect anchor;
  final String title;
  final Key popoverKey;
  final double maxWidth;
  final double maxHeight;
  final IosPopoverPlacement placement;
  final WidgetBuilder builder;

  Widget _card(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(_popoverRadius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
      child: Container(
        key: popoverKey,
        decoration: BoxDecoration(
          color: _popoverCard,
          borderRadius: BorderRadius.circular(_popoverRadius),
          border: Border.all(color: _popoverBorder, width: .7),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .1,
                ),
              ),
            ),
            Container(height: .5, color: _popoverDivider),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: builder(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final width = math.min(size.width - 24, maxWidth);
    final minLeft = media.padding.left + 12;
    final maxLeft = math.max(
      minLeft,
      size.width - media.padding.right - 12 - width,
    );
    final left = (anchor.center.dx - width / 2)
        .clamp(minLeft, maxLeft)
        .toDouble();
    final arrowCenter = (anchor.center.dx - left)
        .clamp(18.0, width - 18.0)
        .toDouble();
    if (placement == IosPopoverPlacement.above) {
      final available = math.max(
        140.0,
        anchor.top - 8 - media.padding.top - 12,
      );
      final totalHeight = math.min(available, maxHeight);
      return Stack(
        children: [
          Positioned(
            left: left,
            width: width,
            bottom: size.height - anchor.top + 8,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: totalHeight),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _card(context),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 9,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _PopoverArrowPainter(
                          centerX: arrowCenter,
                          pointingDown: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final top = anchor.bottom + 8;
    final available = math.max(
      140.0,
      size.height - top - media.padding.bottom - 12,
    );
    final totalHeight = math.min(available, maxHeight);
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: totalHeight),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _card(context),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 9,
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _PopoverArrowPainter(centerX: arrowCenter),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PopoverArrowPainter extends CustomPainter {
  const _PopoverArrowPainter({
    required this.centerX,
    this.pointingDown = false,
  });

  final double centerX;
  final bool pointingDown;

  @override
  void paint(Canvas canvas, Size size) {
    final arrow = Path();
    final outline = Path();
    if (pointingDown) {
      arrow
        ..moveTo(centerX - 7.4, .5)
        ..lineTo(centerX + 7.4, .5)
        ..lineTo(centerX, 7.8)
        ..close();
      outline
        ..moveTo(centerX - 7.1, .8)
        ..lineTo(centerX, 7.8)
        ..lineTo(centerX + 7.1, .8);
    } else {
      arrow
        ..moveTo(centerX - 7.4, 7.8)
        ..lineTo(centerX, .5)
        ..lineTo(centerX + 7.4, 7.8)
        ..close();
      outline
        ..moveTo(centerX - 7.1, 7.5)
        ..lineTo(centerX, .5)
        ..lineTo(centerX + 7.1, 7.5);
    }
    canvas.drawPath(arrow, Paint()..color = _popoverCard);
    canvas.drawPath(
      outline,
      Paint()
        ..color = _popoverBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
  }

  @override
  bool shouldRepaint(covariant _PopoverArrowPainter oldDelegate) =>
      oldDelegate.centerX != centerX ||
      oldDelegate.pointingDown != pointingDown;
}

class IosPopoverSectionTitle extends StatelessWidget {
  const IosPopoverSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 5, 14, 2),
    child: Text(
      title,
      style: TextStyle(
        color: Colors.white.withValues(alpha: .48),
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        letterSpacing: .3,
      ),
    ),
  );
}

class IosPopoverRow extends StatelessWidget {
  const IosPopoverRow({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0x0CFFFFFF) : null,
          border: const Border(
            bottom: BorderSide(color: Color(0x12FFFFFF), width: .5),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              child: selected
                  ? const Icon(
                      CupertinoIcons.checkmark,
                      size: 13,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: selected ? 1 : .86),
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .52),
                        fontSize: 11,
                        height: 1.18,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class IosPopoverHint extends StatelessWidget {
  const IosPopoverHint(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white.withValues(alpha: .62),
        fontSize: 12.5,
        height: 1.3,
      ),
    ),
  );
}

Future<bool?> showIosChaptersPopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) {
  unawaited(session.refreshTimeline());
  return showIosAnchoredPopover<bool>(
    context: context,
    anchorKey: anchorKey,
    title: '章节',
    popoverKey: const ValueKey('ios-player-popover-chapters'),
    maxWidth: 292,
    maxHeight: 360,
    builder: (_) => _ChaptersPopoverContent(session: session),
  );
}

class _ChaptersPopoverContent extends StatelessWidget {
  const _ChaptersPopoverContent({required this.session});

  final PlaybackSession session;

  int _currentIndex(List<PlaybackMarker> chapters, Duration position) {
    var current = -1;
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      if (chapter.start > position) break;
      current = i;
    }
    return current;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([session, session.precision, session.timeline]),
    builder: (context, _) {
      final chapters = session.precision.value.chapters;
      final current = _currentIndex(chapters, session.clock.position);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chapters.isEmpty)
            const IosPopoverHint('当前媒体没有章节信息。')
          else
            for (var i = 0; i < chapters.length; i++)
              IosPopoverRow(
                key: ValueKey('ios-player-chapter-$i'),
                title: chapters[i].title,
                subtitle: _chapterRange(chapters[i], session.clock.duration),
                selected: i == current,
                onTap: () {
                  final id = chapters[i].id;
                  Navigator.of(context).pop();
                  unawaited(session.seekPlaybackMarker(id));
                },
              ),
          Container(height: .5, color: _popoverDivider),
          IosPopoverRow(
            key: const ValueKey('ios-player-markers-manage'),
            title: '管理标记',
            subtitle: '片头片尾、书签与章节',
            selected: false,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    },
  );
}

Future<void> showIosDisplayModePopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) => showIosAnchoredPopover(
  context: context,
  anchorKey: anchorKey,
  title: '画面比例与显示模式',
  popoverKey: const ValueKey('ios-player-popover-display'),
  maxWidth: 284,
  maxHeight: 340,
  builder: (_) => _DisplayModePopoverContent(session: session),
);

class _DisplayModePopoverContent extends StatelessWidget {
  const _DisplayModePopoverContent({required this.session});

  final PlaybackSession session;

  Widget _section(String title, List<Widget> chips) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      IosPopoverSectionTitle(title),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 5.0;
            final width = (constraints.maxWidth - gap * 3) / 4;
            return Wrap(
              spacing: gap,
              runSpacing: 6,
              children: [
                for (final chip in chips) SizedBox(width: width, child: chip),
              ],
            );
          },
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) {
      if (session.engine is! VideoDisplayEngine) {
        return const IosPopoverHint('当前播放后端不支持画面调整。');
      }
      final display = session.displaySettings;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _section('画面比例', [
            for (final value in VideoAspectOverride.values)
              _IosDisplayChip(
                key: ValueKey('ios-player-display-aspect-${value.name}'),
                label: value.displayName,
                selected: display.aspectOverride == value,
                onTap: () => unawaited(
                  session.updateDisplaySettings(
                    (current) => current.copyWith(aspectOverride: value),
                  ),
                ),
              ),
          ]),
          _section('缩放裁切', [
            for (final value in VideoCropMode.values)
              _IosDisplayChip(
                key: ValueKey('ios-player-display-crop-${value.name}'),
                label: value.displayName,
                selected: display.cropMode == value,
                onTap: () => unawaited(
                  session.updateDisplaySettings(
                    (current) => current.copyWith(cropMode: value),
                  ),
                ),
              ),
          ]),
          _section('旋转', [
            for (final value in VideoRotationMode.values)
              _IosDisplayChip(
                key: ValueKey('ios-player-display-rotation-${value.name}'),
                label: value.displayName,
                selected: display.rotationMode == value,
                onTap: () => unawaited(
                  session.updateDisplaySettings(
                    (current) => current.copyWith(rotationMode: value),
                  ),
                ),
              ),
          ]),
          _section('翻转', [
            for (final value in VideoFlipMode.values)
              _IosDisplayChip(
                key: ValueKey('ios-player-display-flip-${value.name}'),
                label: value.displayName,
                selected: display.flipMode == value,
                onTap: () => unawaited(
                  session.updateDisplaySettings(
                    (current) => current.copyWith(flipMode: value),
                  ),
                ),
              ),
          ]),
          _section('去隔行', [
            for (final value in VideoDeinterlaceMode.values)
              _IosDisplayChip(
                key: ValueKey('ios-player-display-deinterlace-${value.name}'),
                label: value.displayName,
                selected: display.deinterlaceMode == value,
                onTap: () => unawaited(
                  session.updateDisplaySettings(
                    (current) => current.copyWith(deinterlaceMode: value),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 4),
        ],
      );
    },
  );
}

class _IosDisplayChip extends StatelessWidget {
  const _IosDisplayChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 27,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: selected ? const Color(0x2EE3A84B) : const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? const Color(0x80E3A84B) : const Color(0x1AFFFFFF),
            width: .7,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: Colors.white.withValues(alpha: selected ? 1 : .78),
              fontSize: 11.5,
              height: 1.1,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    ),
  );
}

String _formatIosSpeedTwoDecimals(double rate) =>
    '${rate.clamp(.5, 3.0).toStringAsFixed(2)}x';

Future<void> showIosSpeedPopover({
  required BuildContext context,
  required GlobalKey anchorKey,
  required PlaybackSession session,
}) => showIosAnchoredPopover(
  context: context,
  anchorKey: anchorKey,
  title: '播放速度',
  popoverKey: const ValueKey('ios-player-popover-speed'),
  placement: IosPopoverPlacement.above,
  maxWidth: 228,
  maxHeight: 276,
  builder: (_) => _SpeedPopoverContent(session: session),
);

class _SpeedPopoverContent extends StatefulWidget {
  const _SpeedPopoverContent({required this.session});

  final PlaybackSession session;

  @override
  State<_SpeedPopoverContent> createState() => _SpeedPopoverContentState();
}

class _SpeedPopoverContentState extends State<_SpeedPopoverContent> {
  double? _drag;

  void _preview(double value) {
    if (!mounted) return;
    setState(() => _drag = value);
    unawaited(widget.session.rate(value, remember: false));
  }

  Future<void> _commit(double value) async {
    if (mounted) setState(() => _drag = null);
    await widget.session.rate(value, remember: true);
  }

  Future<void> _select(double value) async {
    if (mounted) setState(() => _drag = null);
    await widget.session.rate(value);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.session, widget.session.playbackRate]),
    builder: (context, _) {
      final rate = (_drag ?? widget.session.playbackRate.value)
          .clamp(.5, 3.0)
          .toDouble();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 12, 2),
            child: Row(
              children: [
                const Icon(
                  CupertinoIcons.slider_horizontal_3,
                  size: 14,
                  color: Color(0xBFFFFFFF),
                ),
                const SizedBox(width: 6),
                const Text(
                  '自定义',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 7),
            child: _IosSpeedSlider(
              rate: rate,
              onChanged: _preview,
              onCommit: () => unawaited(_commit(_drag ?? rate)),
            ),
          ),
          Container(height: .5, color: _popoverDivider),
          for (final preset in iosPlayerPlaybackRatePresets)
            _IosSpeedPresetRow(
              key: ValueKey('ios-player-speed-${preset.toString()}'),
              label: _formatIosSpeedTwoDecimals(preset),
              selected: (rate - preset).abs() < .001,
              onTap: () => unawaited(_select(preset)),
            ),
        ],
      );
    },
  );
}

class _IosSpeedSlider extends StatelessWidget {
  const _IosSpeedSlider({
    required this.rate,
    required this.onChanged,
    required this.onCommit,
  });

  final double rate;
  final ValueChanged<double> onChanged;
  final VoidCallback onCommit;

  double _valueAt(double dx, double width) {
    if (width <= 0) return 1;
    final fraction = (dx / width).clamp(0.0, 1.0).toDouble();
    final raw = .5 + fraction * (3.0 - .5);
    return ((raw * 20).round() / 20).clamp(.5, 3.0).toDouble();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final fraction = ((rate - .5) / 2.5).clamp(0.0, 1.0).toDouble();
      return Semantics(
        slider: true,
        label: '自定义倍速',
        value: _formatIosSpeedTwoDecimals(rate),
        child: GestureDetector(
          key: const ValueKey('ios-player-speed-slider'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            final next = _valueAt(details.localPosition.dx, width);
            onChanged(next);
            onCommit();
          },
          onHorizontalDragStart: (details) {
            onChanged(_valueAt(details.localPosition.dx, width));
          },
          onHorizontalDragUpdate: (details) {
            onChanged(_valueAt(details.localPosition.dx, width));
          },
          onHorizontalDragEnd: (_) => onCommit(),
          onHorizontalDragCancel: onCommit,
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0x22FFFFFF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x24FFFFFF), width: .7),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: LayoutBuilder(
                builder: (context, inner) {
                  final fill = inner.maxWidth * fraction;
                  final handOnLight = fill > 30;
                  final valueOnLight = fill > inner.maxWidth - 56;
                  const ink = Color(0xFF17171A);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: fill,
                        child: const ColoredBox(color: Color(0xFFF1EFEA)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.hand_draw,
                              size: 15,
                              color: handOnLight ? ink : Colors.white,
                            ),
                            const Spacer(),
                            Text(
                              _formatIosSpeedTwoDecimals(rate),
                              key: const ValueKey(
                                'ios-player-speed-current-value',
                              ),
                              style: TextStyle(
                                color: valueOnLight ? ink : Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _IosSpeedPresetRow extends StatelessWidget {
  const _IosSpeedPresetRow({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Color(0x12FFFFFF), width: .5),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              child: selected
                  ? const Icon(
                      CupertinoIcons.checkmark,
                      size: 13,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: selected ? 1 : .86),
                fontSize: 13,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
