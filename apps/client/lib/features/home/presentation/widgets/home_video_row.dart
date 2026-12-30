import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/widgets/visible_rotation.dart';
import '../../../../ui/theme/design_tokens.dart';
import '../../../../ui/theme/source_sheet_palette.dart';
import '../../domain/home_snapshot.dart';
import 'home_video_card.dart';

class HomeVideoRow extends StatefulWidget {
  const HomeVideoRow({required this.collection, required this.items, super.key})
    : location = null,
      manualCollectionId = null,
      smartCollectionId = null,
      manualTitle = null;

  const HomeVideoRow.manual({
    required String collectionId,
    required String title,
    required this.items,
    super.key,
  }) : location = null,
       collection = null,
       manualCollectionId = collectionId,
       smartCollectionId = null,
       manualTitle = title;

  const HomeVideoRow.smart({
    required String collectionId,
    required String title,
    required this.items,
    super.key,
  }) : location = null,
       collection = null,
       manualCollectionId = null,
       smartCollectionId = collectionId,
       manualTitle = title;

  const HomeVideoRow.library({
    required String this.location,
    required String title,
    required this.items,
    super.key,
  }) : collection = null,
       manualCollectionId = null,
       smartCollectionId = null,
       manualTitle = title;

  final String? location;
  String get rowId =>
      location ?? smartCollectionId ?? manualCollectionId ?? collection!.name;
  bool get landscape =>
      collection == HomeCollection.continueWatching ||
      collection == HomeCollection.recentlyPlayed;
  final HomeCollection? collection;
  final String? manualCollectionId, smartCollectionId, manualTitle;
  final List<HomeVideo> items;
  @override
  State<HomeVideoRow> createState() => _HomeVideoRowState();
}

class _HomeVideoRowState extends State<HomeVideoRow>
    with WidgetsBindingObserver, VisibleRotation<HomeVideoRow> {
  final _scroll = ScrollController();
  double _stride = 172;
  @override
  void didUpdateWidget(HomeVideoRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.firstOrNull?.source.id !=
            widget.items.firstOrNull?.source.id &&
        _scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  bool _hover = false, _dragging = false, _focused = false;
  @override
  Duration get rotationInterval => const Duration(milliseconds: 4800);
  @override
  void advanceRotation() {
    if (_hover ||
        _focused ||
        _dragging ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions ||
        _scroll.position.maxScrollExtent <= 0) {
      return;
    }
    final step = _stride;
    _move(
      (_scroll.offset + step) > _scroll.position.maxScrollExtent
          ? 0
          : _scroll.offset + step,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(double offset) {
    final target = offset.clamp(0.0, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
      return;
    }
    unawaited(
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    syncRotation(
      enabled:
          widget.location == null &&
          widget.items.length > 1 &&
          !_focused &&
          !_hover,
    );
    final progress = widget.landscape;
    final items = widget.items.take(12).toList();
    return LayoutBuilder(
      builder: (context, box) {
        final available = box.maxWidth - 8;
        final scaler = MediaQuery.textScalerOf(context);
        final extra = (scaler.scale(14) - 14).clamp(0.0, 28.0);
        final capacity = progress ? 230 + extra * 6 : 174 + extra * 4;
        final columns = progress && extra == 0 && available >= 460
            ? (available >= 1000
                  ? 4
                  : available >= 670
                  ? 3
                  : 2)
            : ((available + 14) / capacity).round().clamp(1, progress ? 4 : 10);
        final width = ((available + 14) / columns - 14).clamp(
          110.0,
          progress ? 350.0 : 210.0 + extra * 3,
        );
        final height = width * (progress ? 9 / 16 : 1.5);
        _stride = width + 14;
        final step = columns * _stride;
        final row = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          widget.manualTitle ?? widget.collection!.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: DesignTokens.sectionTitle,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (widget.manualCollectionId != null ||
                          widget.smartCollectionId != null)
                        Text(
                          widget.smartCollectionId == null
                              ? '手动整理的专题片单。'
                              : '按规则自动更新。',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.secondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  key: ValueKey('home-more-${widget.rowId}'),
                  onPressed: () => widget.location != null
                      ? context.go(widget.location!)
                      : context.push(
                          widget.smartCollectionId != null
                              ? '/collections/smart/${widget.smartCollectionId}'
                              : widget.manualCollectionId == null
                              ? '/home/collection/${widget.collection!.name}'
                              : '/collections/manual/${widget.manualCollectionId}',
                        ),
                  style:
                      TextButton.styleFrom(
                        foregroundColor: palette.secondary,
                        backgroundColor: Colors.transparent,
                        textStyle: Theme.of(context).textTheme.labelLarge,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            DesignTokens.controlRadius,
                          ),
                        ),
                      ).copyWith(
                        side: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.focused)
                              ? BorderSide(
                                  color: palette.accent,
                                  width: DesignTokens.focusWidth,
                                )
                              : BorderSide.none,
                        ),
                        overlayColor: WidgetStateProperty.resolveWith(
                          (states) =>
                              states.contains(WidgetState.hovered) ||
                                  states.contains(WidgetState.pressed)
                              ? palette.hoverPill
                              : Colors.transparent,
                        ),
                      ),
                  child: available < scaler.scale(13) * 14
                      ? const Tooltip(
                          message: '查看全部',
                          child: Icon(
                            Icons.chevron_right_rounded,
                            semanticLabel: '查看全部',
                          ),
                        )
                      : const Text(
                          '查看全部 ›',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            MouseRegion(
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: SizedBox(
                height:
                    height +
                    26 +
                    (scaler.scale(14) * 1.25).ceil() +
                    (scaler.scale(12) * 1.2).ceil(),
                child: Stack(
                  children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n is ScrollStartNotification) _dragging = true;
                        if (n is ScrollEndNotification) _dragging = false;
                        return false;
                      },
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(
                          dragDevices: {
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.touch,
                            PointerDeviceKind.trackpad,
                          },
                        ),
                        child: ListView.separated(
                          key: PageStorageKey((
                            'home-strip-${widget.rowId}',
                            items.firstOrNull?.source.id,
                          )),
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(
                            top: 8,
                            left: 4,
                            right: 4,
                          ),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 14),
                          itemBuilder: (_, i) => HomeVideoCard(
                            key: ValueKey(items[i].item.identity),
                            video: items[i],
                            progress: progress,
                            stripWidth: width,
                          ),
                        ),
                      ),
                    ),
                    if ((_hover || _focused) && items.length > 1) ...[
                      Positioned(
                        left: 0,
                        top: height / 2 - 10,
                        child: _PageButton(
                          onPressed: () => _move(_scroll.offset - step),
                          tooltip: '上一页',
                          previous: true,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: height / 2 - 10,
                        child: _PageButton(
                          onPressed: () => _move(_scroll.offset + step),
                          tooltip: '下一页',
                          previous: false,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
        return Focus(
          canRequestFocus: false,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: row,
        );
      },
    );
  }
}

class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.onPressed,
    required this.tooltip,
    required this.previous,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final bool previous;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.card.withValues(alpha: .94),
          shape: BoxShape.circle,
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: palette.shadow.withValues(alpha: .12),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: IconButton(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: palette.secondary,
            hoverColor: palette.hoverPill,
            highlightColor: palette.control,
          ),
          iconSize: 20,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          padding: EdgeInsets.zero,
          icon: Icon(previous ? Icons.chevron_left : Icons.chevron_right),
        ),
      ),
    );
  }
}
