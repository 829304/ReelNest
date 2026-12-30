import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/theme/design_tokens.dart';
import '../../../sources/data/artwork_image_pipeline.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../../playback/application/marker_analysis_providers.dart';
import '../../../playback/application/playback_providers.dart';
import '../../../../domain/media.dart';
import '../../../../domain/media_source.dart';
import '../../domain/home_snapshot.dart';
import '../../application/home_source.dart';
import '../../application/home_actions.dart';
import '../../application/home_providers.dart';
import '../../../../ui/theme/source_sheet_palette.dart';
import '../../../../ui/widgets/app_feedback.dart';
import '../../../../ui/widgets/context_menu_shortcut.dart';

/// Shared portrait and landscape cards for home and collection rails.
class HomeVideoCard extends ConsumerStatefulWidget {
  const HomeVideoCard({
    required this.video,
    this.progress = false,
    this.stripWidth,
    super.key,
  });
  final HomeVideo video;
  final bool progress;
  final double? stripWidth;
  @override
  ConsumerState<HomeVideoCard> createState() => _HomeVideoCardState();
}

class _HomeVideoCardState extends ConsumerState<HomeVideoCard> {
  bool _hover = false, _focused = false, _busy = false;
  var _menuRequest = 0;
  late Widget _artwork = _buildArtwork();

  Widget _buildArtwork() {
    final video = widget.video;
    final item = video.item;
    return RepaintBoundary(
      child: LocalMediaArtwork(
        source: video.source,
        item: item,
        backdrop: widget.progress,
        minimumDecodeWidth: widget.progress
            ? homeBackdropDecodeWidth
            : homePosterDecodeWidth,
        placeholder: usesDesktopShell
            ? LocalPosterPlaceholder(
                title: item.cardTitle,
                type: item.displayType,
                showCaption: false,
              )
            : _GlyphPlaceholder(video: video, landscape: widget.progress),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant HomeVideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.video, widget.video) ||
        oldWidget.progress != widget.progress) {
      _artwork = _buildArtwork();
    }
    if (oldWidget.video.item.identity != widget.video.item.identity) {
      _menuRequest++;
    }
  }

  @override
  void dispose() {
    _menuRequest++;
    super.dispose();
  }

  Future<void> _action(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await homeVideoAction(context, ref, widget.video, action);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _menu([Offset? anchor]) async {
    final video = widget.video;
    if (_busy) return;
    final request = ++_menuRequest;
    final identity = video.item.identity;
    var canAnalyze = false;
    final eligibility = markerAnalysisEligibilityProvider(identity);
    final hold = ref.listenManual(eligibility, (_, _) {});
    try {
      canAnalyze = await ref.read(eligibility.future);
    } catch (error) {
      if (mounted &&
          request == _menuRequest &&
          identity == widget.video.item.identity) {
        final message = error is SourceFailure
            ? error.message
            : '无法检查当前条目，请重试。';
        showAppToast(context, message, kind: AppFeedbackKind.error);
      }
    } finally {
      hold.close();
    }
    if (!mounted ||
        request != _menuRequest ||
        identity != widget.video.item.identity) {
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (_busy ||
        box == null ||
        !box.attached ||
        !box.hasSize ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final position = anchor ?? box.localToGlobal(box.size.center(Offset.zero));
    final action = await showMenu<String>(
      context: context,
      position: contextMenuPosition(context, position),
      requestFocus: true,
      items: [
        _menuItem(value: 'play', icon: Icons.play_arrow_rounded, label: '播放'),
        if (widget.progress)
          _menuItem(value: 'details', icon: Icons.info_outline, label: '查看详情'),
        const PopupMenuDivider(),
        _menuItem(
          value: 'watchlist',
          icon: video.entry.watchlist
              ? Icons.bookmark_remove_outlined
              : Icons.bookmark_add_outlined,
          label: video.entry.watchlist ? '移出想看' : '加入想看',
        ),
        _menuItem(
          value: 'favorite',
          icon: video.favorite
              ? Icons.heart_broken_outlined
              : Icons.favorite_border_rounded,
          label: video.favorite ? '取消喜欢' : '喜欢',
        ),
        if (video.entry.hasTrace || video.entry.record.watched)
          _menuItem(
            value: 'clear',
            icon: Icons.history_toggle_off_rounded,
            label: '删除播放记录',
            destructive: true,
          ),
        if (canAnalyze)
          _menuItem(
            value: 'markerAnalysis',
            icon: Icons.auto_awesome_outlined,
            label: '检测片头片尾',
          ),
      ],
    );
    if (action != null &&
        mounted &&
        request == _menuRequest &&
        identity == widget.video.item.identity) {
      if (action == 'details') {
        await context.push(homeDetailLocation(video));
      } else {
        await _action(action);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final item = video.item;
    final activeItem = ref.watch(
      playbackCheckpointProvider.select((id) => id == item.identity),
    );
    final progress = activeItem
        ? ref.watch(
                playbackRecordProvider(item.identity)
                    .select((v) => v.value?.progress),
              ) ??
              video.entry.progress
        : video.entry.progress;
    final palette = SourceSheetPalette.of(context);
    final strip = widget.stripWidth != null;
    final width = widget.stripWidth ?? (widget.progress ? 236.0 : 158.0);
    final height = strip
        ? width * (widget.progress ? 9 / 16 : 1.5)
        : widget.progress
        ? 138.0
        : 236.0;
    final resume =
        progress > 0 &&
        progress < (ref.watch(homeThresholdProvider).value ?? .9) &&
        !video.entry.record.watched;
    final remaining =
        (video.entry.record.duration.inSeconds * (1 - progress) / 60).ceil();
    final details = [
      if (item.type == 'episode')
        item.episodeLabel
      else if (!widget.progress)
        mediaTypes[item.displayType] ?? '媒体',
      if (item.year != null && !widget.progress) '${item.year}',
      if (widget.progress && resume && remaining > 0) '剩余 $remaining 分钟',
      if (resume)
        '已看 ${(progress * 100).round()}%'
      else if (widget.progress)
        video.entry.record.watched || progress > 0 ? '已看完' : '待播放',
    ].join(' · ');
    final highlighted = _hover || _focused;
    final active = highlighted && !MediaQuery.disableAnimationsOf(context);
    final card = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : DesignTokens.hoverMotion,
      transform: Matrix4.translationValues(0, active ? -5 : 0, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DesignTokens.posterRadius),
        border: DesignTokens.focusBorder(
          focused: _focused,
          accent: palette.accent,
        ),
        boxShadow: highlighted
            ? [
                BoxShadow(
                  color: palette.shadow.withValues(alpha: _focused ? .22 : .18),
                  blurRadius: _focused ? 25 : 22,
                  offset: const Offset(0, 8),
                ),
              ]
            : const [],
      ),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Focus(
          canRequestFocus: false,
          onFocusChange: (focused) {
            if (_focused != focused) setState(() => _focused = focused);
          },
          child: GestureDetector(
            onSecondaryTapUp: (details) => _menu(details.globalPosition),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DesignTokens.posterRadius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _artwork,
                  if (!strip || widget.progress)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!strip)
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: const EdgeInsets.all(6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.cardTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    details,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (widget.progress || (strip && resume))
                            LinearProgressIndicator(
                              value: progress.clamp(0, 1),
                              minHeight: 4,
                              borderRadius: BorderRadius.circular(4),
                              backgroundColor: Colors.white38,
                              color: palette.accent,
                            ),
                        ],
                      ),
                    ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: ValueKey('home-open-${item.identity}'),
                      onTap: widget.progress
                          ? () => _action('play')
                          : () => context.push(homeDetailLocation(video)),
                      child: Semantics(
                        button: true,
                        label: item.cardTitle,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  if (highlighted && strip)
                    Positioned(
                      right: 8,
                      bottom: widget.progress ? 20 : 8,
                      child: IconButton.filled(
                        key: ValueKey('home-quick-play-${item.identity}'),
                        tooltip: resume ? '继续播放' : '播放',
                        onPressed: _busy ? null : () => _action('play'),
                        icon: const Icon(Icons.play_arrow_rounded),
                      ),
                    ),
                  if (strip && !widget.progress && !resume)
                    Positioned(
                      left: 10,
                      top: 10,
                      child: IgnorePointer(
                        child: video.entry.record.watched || progress > 0
                            ? const Icon(
                                Icons.check_circle,
                                size: 17,
                                color: Colors.white,
                              )
                            : Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: palette.accent,
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black38,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  if (video.providerRating case final rating?
                      when rating > 0 && !widget.progress)
                    Positioned(
                      right: 9,
                      top: 9,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0x6B000000),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            '★ ${rating.toStringAsFixed(1)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFFFCE4A),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Keep artwork dimensions in sync with the rail during sidebar animation.
    final artwork = SizedBox(width: width, height: height, child: card);
    return ContextMenuShortcut(
      onOpen: _menu,
      child: !strip
          ? artwork
          : SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  artwork,
                  const SizedBox(height: 8),
                  Tooltip(
                    message: item.title,
                    excludeFromSemantics: true,
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        height: 1.25,
                        color: palette.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  PopupMenuItem<String> _menuItem({
    required String value,
    required IconData icon,
    required String label,
    bool destructive = false,
  }) => appContextItem(
    value: value,
    label: label,
    icon: icon,
    destructive: destructive,
    iconKey: ValueKey('home-context-$value-icon'),
  );
}

class _GlyphPlaceholder extends StatelessWidget {
  const _GlyphPlaceholder({required this.video, required this.landscape});
  final HomeVideo video;
  final bool landscape;
  static const _pairs = [
    [Color(0xFF2E90FA), Color(0xFF36BFFA)],
    [Color(0xFF36BFFA), Color(0xFF22D3A8)],
    [Color(0xFFFF9F45), Color(0xFFFFB86B)],
    [Color(0xFFFF5C8A), Color(0xFFFF8FB0)],
    [Color(0xFF5B6CFF), Color(0xFF2E90FA)],
    [Color(0xFFFF5C8A), Color(0xFFD946EF)],
    [Color(0xFF22D3A8), Color(0xFF36BFFA)],
  ];
  @override
  Widget build(BuildContext context) {
    // Swift's hash is process-randomized; a stable seed keeps Flutter redraws
    // consistent while preserving HomeVividTokens' seven accent pairs.
    final seed =
        '${video.item.identity.sourceId}/${video.item.identity.localId}'.runes
            .fold(0, (hash, value) => (hash * 31 + value) & 0x7fffffff);
    final pair = _pairs[seed % _pairs.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            pair[0].withValues(alpha: .92),
            pair[1].withValues(alpha: .76),
          ],
        ),
      ),
      child: Center(
        child: Text(
          video.item.title.characters.firstOrNull ?? '',
          style: TextStyle(
            fontSize: landscape ? 72 : 96,
            fontWeight: FontWeight.w900,
            color: Colors.white.withValues(alpha: .24),
          ),
        ),
      ),
    );
  }
}
