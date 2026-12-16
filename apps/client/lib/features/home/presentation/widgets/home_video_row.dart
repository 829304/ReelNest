import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/theme/source_sheet_palette.dart';
import '../../domain/home_snapshot.dart';
import 'home_video_card.dart';

class HomeVideoRow extends StatefulWidget {
  const HomeVideoRow({required this.collection, required this.items, super.key})
    : manualCollectionId = null,
      smartCollectionId = null,
      manualTitle = null;

  const HomeVideoRow.manual({
    required String collectionId,
    required String title,
    required this.items,
    super.key,
  }) : collection = null,
       manualCollectionId = collectionId,
       smartCollectionId = null,
       manualTitle = title;

  const HomeVideoRow.smart({
    required String collectionId,
    required String title,
    required this.items,
    super.key,
  }) : collection = null,
       manualCollectionId = null,
       smartCollectionId = collectionId,
       manualTitle = title;

  final HomeCollection? collection;
  final String? manualCollectionId, smartCollectionId, manualTitle;
  final List<HomeVideo> items;
  @override
  State<HomeVideoRow> createState() => _HomeVideoRowState();
}

class _HomeVideoRowState extends State<HomeVideoRow> {
  final _scroll = ScrollController();
  Timer? _timer;
  bool _hover = false, _dragging = false, _focused = false;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 4800), (_) {
      if (!mounted ||
          _hover ||
          _focused ||
          _dragging ||
          !TickerMode.valuesOf(context).enabled ||
          MediaQuery.disableAnimationsOf(context) ||
          !_scroll.hasClients ||
          ModalRoute.of(context)?.isCurrent == false ||
          _scroll.position.maxScrollExtent <= 0) {
        return;
      }
      final step = widget.collection == HomeCollection.continueWatching
          ? 250.0
          : 172.0;
      _move(
        (_scroll.offset + step) > _scroll.position.maxScrollExtent
            ? 0
            : _scroll.offset + step,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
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
    final progress = widget.collection == HomeCollection.continueWatching;
    final items = widget.items.take(12).toList();
    final colors = switch (widget.collection) {
      HomeCollection.seriesRecommendations => [
        const Color(0xFFFF9F45),
        const Color(0xFFFF5C8A),
      ],
      HomeCollection.highRated => [
        const Color(0xFFFF9F45),
        const Color(0xFFD946EF),
      ],
      HomeCollection.continueWatching => [
        const Color(0xFF36BFFA),
        const Color(0xFF2E90FA),
      ],
      HomeCollection.recentlyPlayed => [
        const Color(0xFF36BFFA),
        const Color(0xFF5B6CFF),
      ],
      HomeCollection.watchlist => [
        const Color(0xFFFF9F45),
        const Color(0xFFFF5C8A),
      ],
      HomeCollection.favorites => [
        const Color(0xFFFF5C8A),
        const Color(0xFFD946EF),
      ],
      HomeCollection.recentSeries => [
        const Color(0xFF5B6CFF),
        const Color(0xFF2E90FA),
      ],
      null => [const Color(0xFF38BDF8), const Color(0xFF7C4DFF)],
    };
    final step = progress ? 500.0 : 516.0;
    final row = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 5,
              height: 20,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.manualTitle ?? widget.collection!.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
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
              key: ValueKey(
                'home-more-${widget.smartCollectionId ?? widget.manualCollectionId ?? widget.collection!.name}',
              ),
              onPressed: () => context.push(
                widget.smartCollectionId != null
                    ? '/collections/smart/${widget.smartCollectionId}'
                    : widget.manualCollectionId == null
                    ? '/home/collection/${widget.collection!.name}'
                    : '/collections/manual/${widget.manualCollectionId}',
              ),
              style: TextButton.styleFrom(
                foregroundColor: palette.secondary,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: const Text(
                '查看全部 ›',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: SizedBox(
            height: progress ? 146 : 244,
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
                      key: PageStorageKey(
                        'home-strip-${widget.smartCollectionId ?? widget.manualCollectionId ?? widget.collection!.name}',
                      ),
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (_, i) => HomeVideoCard(
                        key: ValueKey(items[i].item.identity),
                        video: items[i],
                        progress: progress,
                      ),
                    ),
                  ),
                ),
                if ((_hover || _focused) && items.length > 1) ...[
                  Positioned(
                    left: 0,
                    top: progress ? 50 : 100,
                    child: _PageButton(
                      onPressed: () => _move(_scroll.offset - step),
                      tooltip: '上一页',
                      previous: true,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: progress ? 50 : 100,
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
