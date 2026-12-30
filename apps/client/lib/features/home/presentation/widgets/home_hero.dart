import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media.dart';
import '../../../sources/application/emby_providers.dart';
import '../../../../ui/widgets/visible_rotation.dart';
import '../../../../ui/theme/app_palette.dart';
import '../../../../ui/theme/design_tokens.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../application/home_actions.dart';
import '../../application/home_providers.dart';
import '../../application/home_artwork_provider.dart';
import '../../domain/home_artwork_palette.dart';
import '../../domain/home_recommendation.dart';
import '../../domain/home_snapshot.dart';

/// Full-width spotlight. Rotation pauses while the user interacts with it.
class HomeHero extends ConsumerStatefulWidget {
  const HomeHero({required this.board, super.key});
  final HomeRecommendation board;
  @override
  ConsumerState<HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends ConsumerState<HomeHero>
    with WidgetsBindingObserver, VisibleRotation<HomeHero> {
  Object get _selection =>
      ('home-hero-selection', widget.board.hero.firstOrNull?.source.id);
  bool _restored = false;
  int _index = 0;
  bool _hover = false, _focused = false, _busy = false;
  DateTime _lastStep = DateTime.fromMillisecondsSinceEpoch(0);
  double _scrollX = 0, _dragX = 0;
  @override
  Duration get rotationInterval => const Duration(seconds: 5);
  @override
  void advanceRotation() {
    // A focus or pointer event may arrive before the next build stops the timer.
    if (!_hover && !_focused && !_busy) _step(1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final saved = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _selection);
    final index = widget.board.hero.indexWhere((v) => v.item.identity == saved);
    if (index >= 0) _index = index;
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    PageStorage.maybeOf(context)?.writeState(
      context,
      widget.board.hero[index].item.identity,
      identifier: _selection,
    );
  }

  @override
  void didUpdateWidget(HomeHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.board.hero;
    if (old.isEmpty || widget.board.hero.isEmpty) {
      _index = 0;
      return;
    }
    final id = old[_index % old.length].item.identity;
    final current = widget.board.hero.indexWhere((v) => v.item.identity == id);
    _index = current >= 0 ? current : 0;
  }

  void _step(int delta, {bool clamp = false}) {
    final count = widget.board.hero.length;
    final now = DateTime.now();
    if (count < 2 || now.difference(_lastStep).inMilliseconds <= 480) return;
    _lastStep = now;
    _select(
      clamp ? (_index + delta).clamp(0, count - 1) : (_index + delta) % count,
    );
  }

  Future<void> _action(HomeVideo video, String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await homeVideoAction(context, ref, video, action);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.board.hero;
    final rotating = syncRotation(
      enabled: slides.length > 1 && !_hover && !_focused && !_busy,
    );
    if (slides.isEmpty) return const SizedBox.shrink();
    final current = _index % slides.length;
    final video = slides[current];
    final reduced = MediaQuery.disableAnimationsOf(context);
    // Hold only the next slide's bytes during automatic rotation. The visible
    // image reuses the same request without decoding an offscreen texture.
    if (rotating) {
      final next = slides[(current + 1) % slides.length];
      final backdrop = next.item.backdropPath;
      final relative = backdrop ?? next.item.posterPath;
      if (next.source.kind.isRemoteVideoSource && relative != null) {
        ref.watch(
          embyDetailImageProvider((
            sourceId: next.source.id,
            itemId: relative,
            backdrop: backdrop != null,
            index: 0,
            width: backdrop != null ? 1280 : 700,
            revision: next.source.lastScan?.millisecondsSinceEpoch ?? 0,
          )).select((_) => null),
        );
      }
    }
    final colors =
        ref.watch(homeArtworkPaletteProvider(video)).value ??
        HomeArtworkPalette.fallback;
    final actions = _actions(video);
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: LayoutBuilder(
        builder: (_, box) => _carousel(
          video,
          current,
          slides.length,
          reduced,
          box.maxWidth,
          colors,
          actions,
        ),
      ),
    );
  }

  Widget _carousel(
    HomeVideo video,
    int current,
    int count,
    bool reduced,
    double width,
    HomeArtworkPalette colors,
    Widget actions,
  ) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = width < 800 || (width < 1000 && scale > 1.4);
    final height =
        (MediaQuery.sizeOf(context).height * .46).clamp(
          compact ? 290.0 : 340.0,
          490.0,
        ) +
        (scale - 1).clamp(0, 3) * 184;
    final inset = DesignTokens.contentInset(width, normal: compact ? 28 : 42);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollInertiaCancelEvent) _scrollX = 0;
          if (count > 1 &&
              event is PointerScrollEvent &&
              event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()) {
            GestureBinding.instance.pointerSignalResolver.register(event, (
              event,
            ) {
              _scrollX += (event as PointerScrollEvent).scrollDelta.dx;
              if (_scrollX.abs() > 42) {
                _step(_scrollX > 0 ? 1 : -1);
                _scrollX = 0;
              }
            });
          }
        },
        child: GestureDetector(
          onHorizontalDragStart: (_) {
            _scrollX = 0;
            _dragX = 0;
          },
          onHorizontalDragUpdate: (details) => _dragX += details.delta.dx,
          onHorizontalDragEnd: (details) {
            if (_dragX.abs() > 42) {
              _step(_dragX < 0 ? 1 : -1);
            }
          },
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 400),
                  child: Material(
                    key: ValueKey(video.item.identity),
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => context.push(homeDetailLocation(video)),
                      hoverColor: Colors.transparent,
                      child: _slide(video, inset, compact, colors),
                    ),
                  ),
                ),
                Positioned(
                  left: inset,
                  right: inset,
                  bottom: compact ? 38 : 54,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      child: actions,
                    ),
                  ),
                ),
                if (count > 1)
                  Positioned(
                    right: inset,
                    bottom: compact ? 6 : 22,
                    child: Row(
                      children: [
                        for (var dot = 0; dot < count; dot++)
                          Semantics(
                            label: '推荐 ${dot + 1}',
                            button: true,
                            selected: dot == current,
                            child: InkResponse(
                              key: ValueKey('home-hero-dot-$dot'),
                              onTap: () => _select(dot),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 10,
                                ),
                                child: AnimatedContainer(
                                  duration: reduced
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  width: dot == current ? 24 : 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: dot == current
                                        ? context.appPalette.accent
                                        : context.appPalette.secondary
                                              .withValues(alpha: .55),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if ((_hover || _focused) && count > 1)
                  for (final previous in [true, false])
                    Align(
                      alignment: previous
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: IconButton(
                        tooltip: previous ? '上一项推荐' : '下一项推荐',
                        onPressed:
                            (previous ? current > 0 : current < count - 1)
                            ? () => _step(previous ? -1 : 1, clamp: true)
                            : null,
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white30,
                          minimumSize: Size(compact ? 28 : 42, 52),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          previous ? Icons.chevron_left : Icons.chevron_right,
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _slide(
    HomeVideo video,
    double inset,
    bool compact,
    HomeArtworkPalette colors,
  ) {
    final item = video.item;
    final page = context.appPalette.page;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(.58, -.32),
          radius: 1.4,
          colors: [
            Color.alphaBlend(
              colors.glowPrimary.withValues(alpha: .36),
              colors.backdrop,
            ),
            const Color(0xff20160f),
          ],
        ),
      ),
    );
    final info = [
      if (video.providerRating case final rating? when rating > 0)
        '★ ${rating.toStringAsFixed(1)}',
      if (item.year != null) '${item.year}',
      if (video.genres.isNotEmpty)
        video.genres.take(2).join(' / ')
      else
        mediaTypes[item.displayType] ?? '媒体',
      if (video.entry.record.duration.inMinutes > 0)
        '${video.entry.record.duration.inMinutes} 分钟',
      if (item.remote?.resolution case final size? when size.isNotEmpty) size,
    ];
    final overview = item.overview?.trim();
    final original = item.originalTitle?.trim();
    return Stack(
      fit: StackFit.expand,
      children: [
        LocalMediaArtwork(
          source: video.source,
          item: item,
          backdrop: true,
          featured: true,
          placeholder: fallback,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              stops: [0, .33, .8],
              colors: [Color(0xF20D0A07), Color(0xAA0D0A07), Color(0x080D0A07)],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .72, 1],
              colors: [page.withValues(alpha: .04), Colors.transparent, page],
            ),
          ),
        ),
        Positioned(
          left: inset,
          right: inset,
          bottom:
              (compact ? 96 : 124) +
              (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 42) *
                  1.5,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    original != null &&
                            original.isNotEmpty &&
                            original != item.title
                        ? original.toUpperCase()
                        : '今日精选',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFFD38A),
                      fontSize: 12,
                      letterSpacing: 3,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.title,
                    key: ValueKey('home-hero-title-${item.identity}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 36 : 52,
                      height: 1.12,
                      letterSpacing: -1,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    info.join('   '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (overview != null && overview.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      overview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFE5E2DD),
                        height: 1.55,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions(HomeVideo video) {
    final resume =
        video.entry.progress > 0 &&
        !video.entry.watched(ref.watch(homeThresholdProvider).value ?? .9);
    Widget action(String label, IconData icon, String name, bool selected) =>
        IconButton(
          key: ValueKey('home-hero-$name'),
          tooltip: label,
          onPressed: _busy ? null : () => _action(video, name),
          style: IconButton.styleFrom(
            backgroundColor: Colors.black38,
            foregroundColor: selected ? const Color(0xfff3bc62) : Colors.white,
            side: const BorderSide(color: Colors.white24),
            shape: const CircleBorder(),
            fixedSize: const Size.square(44),
          ),
          icon: Icon(icon, size: 20),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : () => _action(video, 'play'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xffe6ac50),
            foregroundColor: const Color(0xff211508),
            textStyle: Theme.of(context).textTheme.labelLarge,
            minimumSize: const Size(136, 44),
            shape: const StadiumBorder(),
          ),
          icon: const Icon(Icons.play_arrow_rounded, size: 23),
          label: Text(
            resume ? '继续播放' : '立即播放',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 12),
        action(
          video.entry.watchlist ? '移出想看' : '加入想看',
          video.entry.watchlist ? Icons.check : Icons.add,
          'watchlist',
          video.entry.watchlist,
        ),
        const SizedBox(width: 10),
        action(
          video.favorite ? '取消收藏' : '收藏',
          video.favorite ? Icons.favorite : Icons.favorite_border,
          'favorite',
          video.favorite,
        ),
        const SizedBox(width: 10),
        PopupMenuButton<String>(
          tooltip: '更多操作',
          position: PopupMenuPosition.under,
          icon: const Icon(Icons.more_horiz, color: Colors.white),
          style: IconButton.styleFrom(
            shape: const CircleBorder(),
            fixedSize: const Size.square(44),
            backgroundColor: Colors.black38,
            side: const BorderSide(color: Colors.white24),
          ),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'details', child: Text('查看详情')),
            if (video.entry.hasTrace || video.entry.record.watched)
              const PopupMenuItem(value: 'clear', child: Text('删除播放记录')),
          ],
          onSelected: (choice) {
            if (choice == 'details') {
              context.push(homeDetailLocation(video));
            } else {
              _action(video, choice);
            }
          },
        ),
      ],
    );
  }
}
