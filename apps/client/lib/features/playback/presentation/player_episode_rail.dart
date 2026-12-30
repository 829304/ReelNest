import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/media_source.dart';
import '../../../domain/playback_record.dart';
import '../../sources/presentation/local_media_artwork.dart';
import '../application/playback_session.dart';
import 'player_visuals.dart';

class PlayerEpisodeRail extends StatefulWidget {
  const PlayerEpisodeRail({
    required this.session,
    required this.palette,
    super.key,
  });
  final PlaybackSession session;
  final PlayerPalette palette;

  @override
  State<PlayerEpisodeRail> createState() => _PlayerEpisodeRailState();
}

class _PlayerEpisodeRailState extends State<PlayerEpisodeRail> {
  final _sources = <String, Future<MediaSource>>{};
  final _focus = <MediaIdentity, FocusNode>{};
  ScrollController? _scroll;
  double _viewport = 0;
  int? _pendingIndex;

  // Keep only mounted cards in the focus registry, even in a large series.
  void _register(MediaIdentity id, FocusNode node) => _focus[id] = node;
  void _unregister(MediaIdentity id, FocusNode node) {
    if (_focus[id] == node) _focus.remove(id);
  }

  int get _page => math.max(1, (_viewport / _stride!).floor() - 1);
  void _browse(int direction) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final offset = (scroll.offset + direction * _page * _stride!).clamp(
      0.0,
      scroll.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(offset);
    } else {
      unawaited(
        scroll.animateTo(
          offset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _move(int index, LogicalKeyboardKey key) {
    final scroll = _scroll;
    final items = widget.session.queue.directoryItems;
    if (scroll == null || !scroll.hasClients || items.isEmpty) return;
    final from = _pendingIndex ?? index;
    final target = (switch (key) {
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => items.length - 1,
      LogicalKeyboardKey.pageUp => from - _page,
      LogicalKeyboardKey.pageDown => from + _page,
      LogicalKeyboardKey.arrowLeft => from - 1,
      _ => from + 1,
    }).clamp(0, items.length - 1);
    final id = items[target].identity;
    final start = target * _stride!;
    final end = start + _stride! - _viewport;
    final offset = math.max(end, math.min(start, scroll.offset));
    scroll.jumpTo(offset.clamp(0.0, scroll.position.maxScrollExtent));
    _pendingIndex = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingIndex != target) return;
      _pendingIndex = null;
      final node = _focus[id];
      if (node != null &&
          node.context != null &&
          ModalRoute.isCurrentOf(context) == true) {
        node.requestFocus();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  MediaIdentity? _current;
  double? _stride;
  int? _index;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  // Start at the current episode even for long series. Refreshing records
  // must not pull the viewer away from the cards they are browsing.
  ScrollController _controller(
    List<IndexedMedia> items,
    double stride,
    double viewport,
  ) {
    final current = widget.session.item?.identity;
    final index = items.indexWhere((e) => e.identity == current);
    final offset = (index * stride - (viewport - stride) / 2)
        .clamp(0.0, math.max(0.0, items.length * stride - viewport))
        .toDouble();
    final controller = _scroll ??= ScrollController(
      initialScrollOffset: offset,
      keepScrollOffset: false,
    );
    if (_stride != null &&
        (_current != current || _index != index || _stride != stride)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controller.hasClients) {
          controller.jumpTo(
            offset.clamp(0.0, controller.position.maxScrollExtent),
          );
        }
      });
    }
    _viewport = viewport;
    _current = current;
    _stride = stride;
    _index = index;
    return controller;
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final scroll = _scroll;
      if (scroll != null && scroll.hasClients) {
        scroll.position.pointerScroll(event.scrollDelta.dy);
      }
    });
  }

  Widget _image(IndexedMedia item) {
    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff554839), Color(0xff211e1d)],
        ),
      ),
      child: Center(
        child: Icon(Icons.live_tv_rounded, color: Colors.white38, size: 32),
      ),
    );
    if (item.posterPath == null && item.backdropPath == null) return fallback;
    final id = item.identity.sourceId;
    return FutureBuilder<MediaSource>(
      future: _sources.putIfAbsent(
        id,
        () => widget.session.sources.source(id, includeCounts: false),
      ),
      builder: (_, snapshot) {
        final source = snapshot.data;
        if (source == null || source.id != id) return fallback;
        return LocalMediaArtwork(
          source: source,
          item: item,
          backdrop: true,
          minimumDecodeWidth: 256,
          placeholder: fallback,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final session = widget.session;
      final items = session.queue.directoryItems;
      final size = MediaQuery.sizeOf(context);
      final inset = (size.width * .05).clamp(14.0, 64.0);
      final scaler = MediaQuery.textScalerOf(context);
      final labels = scaler.scale(15) * 1.3 + scaler.scale(13) * 1.3 + 20;
      final bottom = (size.height * .035).clamp(10.0, 36.0);
      final width = math.min(
        (size.width * .19).clamp(150.0, 252.0),
        math.max(100.0, (size.height - labels - bottom - 70) * 16 / 9),
      );
      final stride = width + 16;
      final scroll = _controller(items, stride, size.width - inset * 2 + 16);
      final height = width * 9 / 16 + labels;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height),
        child: SingleChildScrollView(
          primary: false,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0x99000000),
                  Color(0xed080706),
                ],
                stops: [0, .36, 1],
              ),
            ),
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(inset, 12, inset, 6),
                    child: Row(
                      children: [
                        Text(
                          '${items.length} 集',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            shadows: [Shadow(blurRadius: 6)],
                          ),
                        ),
                        const Spacer(),
                        if (items.length * stride > _viewport &&
                            size.width >= 300)
                          for (final direction in [-1, 1])
                            IconButton(
                              tooltip: direction < 0 ? '向前浏览' : '向后浏览',
                              color: Colors.white,
                              icon: Icon(
                                direction < 0
                                    ? Icons.chevron_left_rounded
                                    : Icons.chevron_right_rounded,
                              ),
                              onPressed: () => _browse(direction),
                            ),
                        PlayerPanelClose(
                          palette: widget.palette,
                          tooltip: '关闭选集',
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: height,
                    child: Listener(
                      onPointerSignal: _wheel,
                      child: ListView.builder(
                        key: const ValueKey('player-episode-list'),
                        controller: scroll,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.only(
                          left: inset,
                          right: math.max(0, inset - 16),
                        ),
                        itemExtent: stride,
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final id = item.identity;
                          return Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: _EpisodeCard(
                              key: ValueKey(
                                'episode-${id.sourceId}-${id.localId}',
                              ),
                              register: _register,
                              unregister: _unregister,
                              onMove: (key) => _move(index, key),
                              item: item,
                              current: id == session.item?.identity,
                              record: session.queueRecords[id],
                              image: _image(item),
                              accent: widget.palette.accent,
                              onTap: () {
                                Navigator.pop(context);
                                if (id != session.item?.identity) {
                                  unawaited(session.open(id));
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  SizedBox(height: bottom),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _EpisodeCard extends StatefulWidget {
  const _EpisodeCard({
    required this.register,
    required this.unregister,
    required this.onMove,
    required this.item,
    required this.current,
    required this.record,
    required this.image,
    required this.accent,
    required this.onTap,
    super.key,
  });
  final void Function(MediaIdentity, FocusNode) register, unregister;
  final ValueChanged<LogicalKeyboardKey> onMove;
  final IndexedMedia item;
  final bool current;
  final PlaybackRecord? record;
  final Widget image;
  final Color accent;
  final VoidCallback onTap;
  @override
  State<_EpisodeCard> createState() => _EpisodeCardState();
}

class _EpisodeCardState extends State<_EpisodeCard> {
  final _node = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.register(widget.item.identity, _node);
  }

  @override
  void dispose() {
    widget.unregister(widget.item.identity, _node);
    _node.dispose();
    super.dispose();
  }

  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final record = widget.record;
    final number = item.episodeNumber;
    final season = item.seasonNumber;
    final title = number == null ? item.title : '第 $number 集';
    final name = item.title.trim();
    final named =
        name.isNotEmpty &&
        name != item.episodeLabel &&
        name.replaceAll(' ', '') != title.replaceAll(' ', '');
    final subtitle = [
      if (season != null) '第 $season 季',
      if (named) name else if (season != null && number != null) title,
    ].join(' · ');
    final progress = record?.progress ?? 0;
    final watched = record?.watched == true;
    final details = [
      title,
      if (subtitle.isNotEmpty) subtitle,
      if (record != null && record.duration > Duration.zero)
        '${record.duration.inMinutes} 分钟',
      if (widget.current)
        '正在播放'
      else if (watched)
        '已看'
      else if (progress > .02)
        '看到 ${(100 * progress).round()}%',
    ].join(' · ');
    final highlight = _hover || _focused;
    final radius = BorderRadius.circular(14);
    return Semantics(
      selected: widget.current,
      button: true,
      child: Tooltip(
        message: details,
        child: CallbackShortcuts(
          bindings: {
            for (final key in const [
              LogicalKeyboardKey.arrowLeft,
              LogicalKeyboardKey.arrowRight,
              LogicalKeyboardKey.home,
              LogicalKeyboardKey.end,
              LogicalKeyboardKey.pageUp,
              LogicalKeyboardKey.pageDown,
            ])
              SingleActivator(key): () => widget.onMove(key),
          },
          child: InkWell(
            focusNode: _node,
            autofocus: widget.current,
            onTap: widget.onTap,
            onHover: (v) => setState(() => _hover = v),
            onFocusChange: (v) => setState(() => _focused = v),
            borderRadius: radius,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(borderRadius: radius),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        width: _focused
                            ? 3
                            : widget.current || highlight
                            ? 2
                            : 1,
                        color: widget.current
                            ? widget.accent
                            : highlight
                            ? Colors.white
                            : Colors.white12,
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.image,
                        if (widget.current)
                          Positioned(
                            left: 9,
                            bottom: 9,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                Icons.equalizer_rounded,
                                color: widget.accent,
                                size: 18,
                              ),
                            ),
                          ),
                        if (watched)
                          const Positioned(
                            right: 9,
                            top: 9,
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 19,
                              color: Colors.white,
                              shadows: [Shadow(blurRadius: 6)],
                            ),
                          ),
                        if (!widget.current &&
                            !watched &&
                            progress > .02 &&
                            progress < 1)
                          Positioned(
                            left: 10,
                            right: 10,
                            bottom: 8,
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 3,
                              color: widget.accent,
                              backgroundColor: Colors.black45,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    height: 1.3,
                    color: widget.current ? widget.accent : Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    color: highlight ? Colors.white : Colors.white70,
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
