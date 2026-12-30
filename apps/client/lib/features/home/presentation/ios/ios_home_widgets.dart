import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../sources/data/artwork_image_pipeline.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../../ratings/application/ratings_providers.dart';
import '../../../ratings/domain/media_rating.dart';
import '../../application/ios_detail_artwork_providers.dart';
import '../../domain/home_snapshot.dart';
import 'ios_rating_row.dart';

/// Width of the 16:9 continue-watching card on the home rail.
const double iosHomeContinueWidth = 244;

/// Height of the full-bleed iOS home hero, including the status-bar area.
///
/// Sizes the hero so that, on first screen, the complete continue-watching
/// banner sits just above the floating dock with a small breathing gap.
double iosHomeHeroHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final scaler = MediaQuery.textScalerOf(context);
  // Matches the first IosHomeRailHeader: top 4 + title line + bottom 12.
  final headerBlock = 4 + scaler.scale(20) * 1.15 + 12;
  const continueCardHeight = iosHomeContinueWidth * 9 / 16;
  // Small gap between the continue card and the floating dock.
  const cardGap = 10.0;
  final belowHero =
      iosDockBottom(context) +
      iosTabBarHeight +
      cardGap +
      headerBlock +
      continueCardHeight;
  return (size.height - belowHero).clamp(360.0, 680.0);
}

/// Full-bleed featured carousel for the iOS home page.
class IosHomeHero extends StatefulWidget {
  const IosHomeHero({
    required this.items,
    required this.fallbackSubtitle,
    required this.onOpen,
    this.onPageChanged,
    super.key,
  });

  final List<HomeVideo> items;
  final String? fallbackSubtitle;
  final ValueChanged<HomeVideo> onOpen;
  final ValueChanged<int>? onPageChanged;

  @override
  State<IosHomeHero> createState() => _IosHomeHeroState();
}

class _IosHomeHeroState extends State<IosHomeHero> {
  final _controller = PageController();
  Timer? _timer;
  int _page = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _advance());
  }

  @override
  void didUpdateWidget(IosHomeHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page >= widget.items.length) {
      _page = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) _controller.jumpToPage(0);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _advance() {
    if (!mounted ||
        widget.items.length < 2 ||
        _dragging ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false ||
        MediaQuery.disableAnimationsOf(context) ||
        !_controller.hasClients) {
      return;
    }
    final next = (_page + 1) % widget.items.length;
    unawaited(
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _goTo(int index) async {
    if (index == _page || !_controller.hasClients) return;
    HapticFeedback.selectionClick();
    await _controller.animateToPage(
      index,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final p = IosPalette.of(context);
    final height = iosHomeHeroHeight(context);
    final current = _page.clamp(0, items.length - 1);
    return SizedBox(
      key: const ValueKey('ios-home-hero'),
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification &&
                  notification.dragDetails != null) {
                _dragging = true;
              } else if (notification is ScrollEndNotification) {
                _dragging = false;
              }
              return false;
            },
            child: PageView.builder(
              controller: _controller,
              itemCount: items.length,
              onPageChanged: (index) {
                widget.onPageChanged?.call(index);
                if (mounted) setState(() => _page = index);
              },
              itemBuilder: (_, index) => _IosHomeHeroSlide(
                index: index,
                video: items[index],
                fallbackSubtitle: widget.fallbackSubtitle,
                onOpen: widget.onOpen,
                count: items.length,
                current: current,
                onSelected: _goTo,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 28,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.background.withValues(alpha: 0), p.background],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IosHomeHeroSlide extends ConsumerWidget {
  const _IosHomeHeroSlide({
    required this.index,
    required this.video,
    required this.fallbackSubtitle,
    required this.onOpen,
    required this.count,
    required this.current,
    required this.onSelected,
  });

  final int index;
  final HomeVideo video;
  final String? fallbackSubtitle;
  final ValueChanged<HomeVideo> onOpen;
  final int count;
  final int current;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = video.item;
    final genres = item.remote?.genres.isNotEmpty == true
        ? item.remote!.genres
        : video.genres;
    final rating = video.providerRating;
    final overview = item.overview?.trim();
    final kind = mediaTypes[item.displayType] ?? '媒体';
    final metaParts = [
      kind,
      if (item.year != null) '${item.year}',
      if (genres.isNotEmpty) genres.take(2).join(' / '),
    ].where((part) => part.isNotEmpty).join('  |  ');
    final fallback = IosHomeArtworkPlaceholder(
      video: video,
      landscape: true,
      hero: true,
    );
    final revision = video.source.lastScan?.millisecondsSinceEpoch ?? 0;
    final remoteArtwork = ref
        .watch(
          iosMovieRemoteArtworkProvider((
            identity: item.identity,
            revision: revision,
          )),
        )
        .value;
    final coverArtwork = ref
        .watch(
          iosMovieCoverArtworkProvider((
            identity: item.identity,
            revision: revision,
            hasPoster: item.posterPath != null,
          )),
        )
        .value;
    final artwork = remoteArtwork ?? coverArtwork;
    final rawLogo = ref
        .watch(
          iosMovieLogoProvider((identity: item.identity, revision: revision)),
        )
        .value;
    final palette = artwork?.palette;
    final logoBytes = rawLogo != null && iosLogoContrasts(rawLogo, palette)
        ? rawLogo.bytes
        : null;
    MediaRatings? externalRatings;
    final tmdbId = item.remote?.tmdbId;
    if (tmdbId != null && tmdbId > 0) {
      externalRatings = ref
          .watch(
            mediaRatingsProvider((
              mediaType: item.isSeries ? 'show' : 'movie',
              tmdbId: tmdbId.toString(),
              imdbId: null,
            )),
          )
          .value;
    }
    final ratingItems = externalRatings?.items ?? const <MediaRating>[];
    final ambientDark = palette?.isDark ?? true;
    final foreground = palette == null
        ? Colors.white
        : ambientDark
        ? Colors.white
        : const Color(0xFF171717);
    final secondary = foreground.withValues(alpha: ambientDark ? .86 : .80);
    final starColor = ambientDark
        ? const Color(0xFFF2C36B)
        : const Color(0xFFC98621);
    final titleShadows = ambientDark || palette == null
        ? const [
            Shadow(
              color: Color(0xB3000000),
              blurRadius: 24,
              offset: Offset(0, 5),
            ),
          ]
        : null;
    final textShadows = ambientDark || palette == null
        ? const [Shadow(color: Color(0xA6000000), blurRadius: 12)]
        : null;
    final gradientColors = palette == null
        ? const [
            Color(0x8C000000),
            Color(0x47000000),
            Color(0x12000000),
            Color(0x52000000),
            Color(0xC7000000),
            Color(0xE6000000),
            Color(0xFA000000),
          ]
        : ambientDark
        ? [
            const Color(0x59000000),
            const Color(0x1F000000),
            const Color(0x00000000),
            palette.background.withValues(alpha: .18),
            palette.background.withValues(alpha: .62),
            palette.background.withValues(alpha: .90),
            palette.background,
          ]
        : [
            palette.background.withValues(alpha: .26),
            palette.background.withValues(alpha: .06),
            const Color(0x00000000),
            palette.background.withValues(alpha: .28),
            palette.background.withValues(alpha: .72),
            palette.background.withValues(alpha: .92),
            palette.background,
          ];

    Widget fallbackTitle() => Text(
      item.title,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: foreground,
        fontSize: 31,
        height: 1.1,
        fontWeight: FontWeight.w800,
        letterSpacing: -.7,
        shadows: titleShadows,
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onOpen(video);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (artwork != null)
            Image.memory(
              artwork.bytes,
              key: ValueKey('ios-home-hero-image-$index'),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => fallback,
            )
          else
            fallback,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .18, .42, .60, .76, .90, 1],
                colors: gradientColors,
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KeyedSubtree(
                  key: ValueKey('ios-hero-title-$index'),
                  child: Semantics(
                    header: true,
                    label: logoBytes != null ? item.title : null,
                    excludeSemantics: logoBytes != null,
                    child: logoBytes != null
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: iosTitleLogoMaxWidth,
                                maxHeight: iosTitleLogoMaxHeight,
                              ),
                              child: Image.memory(
                                logoBytes,
                                key: ValueKey('ios-hero-logo-$index'),
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) => fallbackTitle(),
                              ),
                            ),
                          )
                        : fallbackTitle(),
                  ),
                ),
                const SizedBox(height: 9),
                Text.rich(
                  TextSpan(
                    children: [
                      if (rating != null && rating > 0) ...[
                        TextSpan(
                          text: '★ ${rating.toStringAsFixed(1)}',
                          style: TextStyle(color: starColor),
                        ),
                        if (metaParts.isNotEmpty) const TextSpan(text: '  |  '),
                      ],
                      if (metaParts.isNotEmpty) TextSpan(text: metaParts),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondary,
                    fontSize: 13,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    shadows: textShadows,
                  ),
                ),
                const SizedBox(height: 11),
                Text(
                  overview?.isNotEmpty == true
                      ? overview!
                      : fallbackSubtitle ?? '从你的媒体库中挑选适合现在观看的内容。',
                  textAlign: TextAlign.left,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondary,
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w400,
                    shadows: textShadows,
                  ),
                ),
                if (ratingItems.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  IosRatingsRow(
                    ratings: ratingItems,
                    labelColor: secondary,
                    padding: EdgeInsets.zero,
                  ),
                ],
                if (count > 1) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: _IosHeroDots(
                      count: count,
                      current: current,
                      onSelected: onSelected,
                      activeColor: foreground,
                      inactiveColor: foreground.withValues(
                        alpha: ambientDark ? .38 : .32,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IosHeroDots extends StatelessWidget {
  const _IosHeroDots({
    required this.count,
    required this.current,
    required this.onSelected,
    this.activeColor = Colors.white,
    this.inactiveColor = const Color(0x61FFFFFF),
  });

  final int count;
  final int current;
  final ValueChanged<int> onSelected;
  final Color activeColor, inactiveColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < count; index++)
          Semantics(
            button: true,
            selected: index == current,
            label: '精选推荐 ${index + 1}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(index),
              child: SizedBox(
                key: ValueKey('ios-hero-dot-$index'),
                width: 24,
                height: 24,
                child: Center(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: index == current ? activeColor : inactiveColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A portrait 2:3 poster card with title and metadata below the artwork.
class IosHomePosterCard extends StatelessWidget {
  const IosHomePosterCard({
    required this.video,
    required this.onTap,
    this.width = 132,
    this.selectionMode = false,
    this.selected = false,
    this.onLongPress,
    this.onMore,
    super.key,
  });

  final HomeVideo video;
  final VoidCallback onTap;
  final double width;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final item = video.item;
    final progress = video.entry.progress;
    final watched = video.entry.record.watched;
    final rating = video.providerRating;
    final kind = mediaTypes[item.displayType] ?? '媒体';
    final meta = [
      if (item.year != null) '${item.year}',
      kind,
      if (watched)
        '已看'
      else if (progress > .02 && progress < .98)
        '已看 ${(progress * 100).round()}%',
    ].join(' · ');
    final semantic = [
      item.title,
      if (item.year != null) '${item.year}',
      kind,
      if (rating != null && rating > 0) '评分 ${rating.toStringAsFixed(1)}',
      if (progress > .02 && progress < .98) '已看 ${(progress * 100).round()}%',
    ].join('，');

    return Semantics(
      button: true,
      selected: selectionMode ? selected : null,
      label: semantic,
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: _IosPressableScale(
          onTap: onTap,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 2 / 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LocalMediaArtwork(
                          source: video.source,
                          item: item,
                          minimumDecodeWidth: homePosterDecodeWidth,
                          placeholder: IosHomeArtworkPlaceholder(
                            video: video,
                            landscape: false,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [.55, 1],
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: .28),
                              ],
                            ),
                          ),
                        ),
                        if (rating != null && rating > 0)
                          Positioned(
                            top: 8,
                            right: onMore != null && !selectionMode ? 40 : 8,
                            child: _IosImageBadge(
                              label: '★ ${rating.toStringAsFixed(1)}',
                              color: const Color(0xFFF2C36B),
                            ),
                          ),
                        if (onMore != null && !selectionMode)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Semantics(
                              button: true,
                              label: '${item.title} 更多操作',
                              child: CupertinoButton(
                                key: ValueKey(
                                  'ios-library-more-${item.identity.sourceId}-${item.identity.localId}',
                                ),
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(28, 28),
                                onPressed: onMore,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Color(0x99000000),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.ellipsis,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (watched && !selectionMode)
                          const Positioned(
                            top: 8,
                            left: 8,
                            child: _IosImageIconBadge(
                              icon: CupertinoIcons.checkmark_circle_fill,
                            ),
                          ),
                        if (selectionMode)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: selected
                                    ? p.accent
                                    : const Color(0x73000000),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xCCFFFFFF),
                                  width: 1.2,
                                ),
                              ),
                              child: selected
                                  ? Icon(
                                      CupertinoIcons.checkmark,
                                      size: 14,
                                      color: p.onAccent,
                                    )
                                  : null,
                            ),
                          ),
                        if (selected)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0x2EE3A84B),
                                border: Border.all(color: p.accent, width: 2),
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        if (progress > .02 && progress < .98)
                          Positioned(
                            left: 10,
                            right: 10,
                            bottom: 9,
                            child: _IosProgressBar(
                              progress: progress,
                              height: 3,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.subhead(p).copyWith(
                    color: p.label,
                    fontSize: 13.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.caption(p).copyWith(
                    color: p.secondaryLabel,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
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

/// A 16:9 continue-watching card with its title and progress on the image.
class IosHomeContinueCard extends StatelessWidget {
  const IosHomeContinueCard({
    required this.video,
    required this.onTap,
    this.width = 244,
    super.key,
  });

  final HomeVideo video;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final item = video.item;
    final progress = video.entry.progress;
    final record = video.entry.record;
    final timeLabel = record.duration > Duration.zero
        ? '${_playbackClock(record.position)} / ${_playbackClock(record.duration)}'
        : '';
    final secondary = [
      if (item.type == 'episode') item.episodeLabel,
      if (item.year != null) '${item.year}',
    ].join(' · ');
    final semantic = [
      item.title,
      if (secondary.isNotEmpty) secondary,
      if (timeLabel.isNotEmpty) timeLabel,
      '继续观看',
    ].join('，');

    return Semantics(
      button: true,
      label: semantic,
      excludeSemantics: true,
      child: _IosPressableScale(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LocalMediaArtwork(
                    source: video.source,
                    item: item,
                    backdrop: true,
                    minimumDecodeWidth: homeBackdropDecodeWidth,
                    placeholder: IosHomeArtworkPlaceholder(
                      video: video,
                      landscape: true,
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [.28, .7, 1],
                        colors: [
                          Colors.transparent,
                          Color(0x73000000),
                          Color(0xF2000000),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0x3D000000),
                        border: Border.all(
                          color: const Color(0xB3FFFFFF),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        CupertinoIcons.play_fill,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            shadows: [
                              Shadow(color: Color(0x99000000), blurRadius: 8),
                            ],
                          ),
                        ),
                        if (secondary.isNotEmpty || timeLabel.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  secondary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xD1FFFFFF),
                                    fontSize: 11.5,
                                    height: 1.2,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (timeLabel.isNotEmpty)
                                Text(
                                  timeLabel,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: Color(0xE6FFFFFF),
                                    fontSize: 11.5,
                                    height: 1.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (progress > .02) ...[
                          const SizedBox(height: 8),
                          _IosProgressBar(progress: progress, height: 3.5),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _playbackClock(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// Section header shared by the horizontal home rails.
class IosHomeRailHeader extends StatelessWidget {
  const IosHomeRailHeader({
    required this.title,
    this.subtitle,
    this.action,
    this.topPadding = 20,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, topPadding, 20, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: IosText.title(p).copyWith(fontSize: 20, height: 1.15),
              ),
            ),
          ),
          if (action != null)
            action!
          else if (subtitle != null)
            Text(
              subtitle!,
              style: IosText.footnote(p, color: p.secondaryLabel),
            ),
        ],
      ),
    );
  }
}

/// Warm abstract artwork used when a remote item has no cached poster or
/// backdrop yet. Real items always render through [LocalMediaArtwork].
class IosHomeArtworkPlaceholder extends StatelessWidget {
  const IosHomeArtworkPlaceholder({
    required this.video,
    required this.landscape,
    this.hero = false,
    super.key,
  });

  final HomeVideo video;
  final bool landscape;
  final bool hero;

  static const _palettes = [
    [Color(0xFF351B10), Color(0xFF8C4A1F), Color(0xFFF2B968)],
    [Color(0xFF1B1A24), Color(0xFF4E2C3E), Color(0xFFE19B68)],
    [Color(0xFF132026), Color(0xFF2C5860), Color(0xFFE2B36A)],
    [Color(0xFF24180F), Color(0xFF6A3E18), Color(0xFFF0B45C)],
    [Color(0xFF2A1D27), Color(0xFF5F3448), Color(0xFFE9A674)],
    [Color(0xFF1D1C15), Color(0xFF50502A), Color(0xFFDDBB70)],
  ];

  @override
  Widget build(BuildContext context) {
    final identity = video.item.identity;
    final seed = '${identity.sourceId}/${identity.localId}'.runes.fold(
      0,
      (hash, value) => (hash * 31 + value) & 0x7fffffff,
    );
    final palette = _palettes[seed % _palettes.length];
    if (landscape) {
      return ClipRect(
        child: SizedBox.expand(
          child: CustomPaint(
            painter: _IosLandscapePlaceholderPainter(
              palette: palette,
              seed: seed,
              hero: hero,
            ),
          ),
        ),
      );
    }
    final title = video.item.title.trim();
    final glyph = title.runes.isEmpty
        ? '影'
        : String.fromCharCode(title.runes.first);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette[0], palette[1]],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(.72, -.62),
                radius: 1.05,
                colors: [palette[2].withValues(alpha: .46), Colors.transparent],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-.8, .9),
                radius: 1.25,
                colors: [
                  Colors.black.withValues(alpha: .32),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          Positioned(
            right: -12,
            bottom: -26,
            child: ExcludeSemantics(
              child: Text(
                glyph,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .13),
                  fontSize: 104,
                  height: 1,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.62, 1],
                colors: [Colors.transparent, Color(0x40000000)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Abstract cinematic still used for wide artwork placeholders (hero, preview
/// banners and 16:9 cards) before real server backdrops are cached.
class _IosLandscapePlaceholderPainter extends CustomPainter {
  const _IosLandscapePlaceholderPainter({
    required this.palette,
    required this.seed,
    required this.hero,
  });

  final List<Color> palette;
  final int seed;
  final bool hero;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette[0],
            palette[1],
            Color.lerp(palette[0], Colors.black, .48)!,
          ],
          stops: const [0, .56, 1],
        ).createShader(rect),
    );

    final lightX = .58 + (seed % 5) * .06;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(lightX, -.55),
          radius: 1.05,
          colors: [
            palette[2].withValues(alpha: hero ? .52 : .42),
            palette[2].withValues(alpha: .14),
            Colors.transparent,
          ],
          stops: const [0, .45, 1],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.85, .78),
          radius: 1.1,
          colors: [
            Color.lerp(palette[1], Colors.black, .22)!.withValues(alpha: .55),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    // Soft out-of-focus lights in the upper third.
    for (var i = 0; i < 3; i++) {
      final center = Offset(
        size.width * (.62 + i * .14),
        size.height * (.16 + (i.isEven ? .02 : .11)),
      );
      final radius = size.shortestSide * (.10 + i * .025);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = palette[2].withValues(alpha: .11 - i * .025)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.2),
      );
    }

    // Layered horizon silhouettes give the placeholder depth without text.
    Path ridge(double baseY, double amplitude, double shift) {
      final path = Path()..moveTo(0, size.height * baseY);
      path.quadraticBezierTo(
        size.width * (.22 + shift),
        size.height * (baseY - amplitude),
        size.width * .48,
        size.height * (baseY - amplitude * .25),
      );
      path.quadraticBezierTo(
        size.width * .74,
        size.height * (baseY + amplitude * .6),
        size.width,
        size.height * (baseY - amplitude * .5),
      );
      path
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      return path;
    }

    canvas.drawPath(
      ridge(.76, .15, 0),
      Paint()
        ..color = Color.lerp(
          palette[0],
          Colors.black,
          .36,
        )!.withValues(alpha: .84),
    );
    canvas.drawPath(
      ridge(.85, .09, .08),
      Paint()
        ..color = Color.lerp(
          palette[0],
          Colors.black,
          .66,
        )!.withValues(alpha: .92),
    );

    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.05,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: hero ? .26 : .34),
          ],
          stops: const [.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _IosLandscapePlaceholderPainter oldDelegate) =>
      oldDelegate.seed != seed ||
      oldDelegate.hero != hero ||
      oldDelegate.palette != palette;
}

class _IosPressableScale extends StatefulWidget {
  const _IosPressableScale({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_IosPressableScale> createState() => _IosPressableScaleState();
}

class _IosPressableScaleState extends State<_IosPressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed && !reduced ? .97 : 1,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _IosProgressBar extends StatelessWidget {
  const _IosProgressBar({required this.progress, required this.height});

  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final value = progress.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0x59FFFFFF)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value,
              child: const ColoredBox(color: Color(0xFFE9B45C)),
            ),
          ],
        ),
      ),
    );
  }
}

class _IosImageBadge extends StatelessWidget {
  const _IosImageBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x73000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x2EFFFFFF), width: .7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: 11,
            height: 1.05,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _IosImageIconBadge extends StatelessWidget {
  const _IosImageIconBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0x8C000000),
        shape: BoxShape.circle,
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Icon(icon, size: 13, color: const Color(0xFFE9B45C)),
      ),
    );
  }
}
