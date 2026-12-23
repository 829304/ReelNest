import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
import '../../../home/application/ios_movie_work.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../application/playback_providers.dart';
import '../../application/playback_session.dart';
import 'ios_player_panels.dart';

/// Episodes of the current series or the ordered parts of a split movie.
/// Regular single movies return an empty list (no directory entry).
List<IndexedMedia> iosEpisodeDirectoryItems(PlaybackSession session) {
  final current = session.item;
  if (current == null) return const [];
  final sequence = session.queue.sequence;
  if (sequence.isEmpty) return const [];
  final currentEntry = sequence.firstWhere(
    (item) => item.identity == current.identity,
    orElse: () => current,
  );
  if (currentEntry.type == 'episode' || current.type == 'episode') {
    final parent = currentEntry.parentId ?? current.parentId;
    final episodes = sequence
        .where(
          (item) =>
              (item.type == 'episode' || item.identity == current.identity) &&
              (parent == null || item.parentId == parent),
        )
        .toList(growable: false);
    return episodes.length > 1 ? List.unmodifiable(episodes) : const [];
  }
  if (currentEntry.type == 'movie' || current.type == 'movie') {
    final part =
        parseIosMoviePartTitle(currentEntry.title) ??
        parseIosMoviePartTitle(current.title);
    if (part != null) {
      final parts = sequence
          .where((item) {
            final candidate = parseIosMoviePartTitle(item.title);
            return candidate != null &&
                candidate.normalizedBase == part.normalizedBase;
          })
          .toList(growable: false);
      if (parts.length > 1) return List.unmodifiable(parts);
    }
  }
  return const [];
}

String iosDirectoryPrimaryLabel(IndexedMedia item) {
  if (item.type == 'episode') {
    final number = item.episodeNumber;
    if (number != null) return '第 $number 集';
    return item.title;
  }
  final part = parseIosMoviePartTitle(item.title);
  if (part != null) return part.label;
  return item.title;
}

String? iosDirectorySecondaryLabel(IndexedMedia item) {
  if (item.type == 'episode') {
    final title = item.title.trim();
    final primary = iosDirectoryPrimaryLabel(item);
    if (title.isNotEmpty && title != primary) return title;
    final season = item.seasonNumber;
    final number = item.episodeNumber;
    if (season != null && number != null) return '第$season季, 第$number集';
    return null;
  }
  final part = parseIosMoviePartTitle(item.title);
  return part == null ? null : item.title.trim();
}

class IosPlayerEpisodeRail extends ConsumerStatefulWidget {
  const IosPlayerEpisodeRail({
    required this.items,
    required this.currentIdentity,
    required this.onSelect,
    super.key,
  });

  final List<IndexedMedia> items;
  final MediaIdentity? currentIdentity;
  final ValueChanged<IndexedMedia> onSelect;

  @override
  ConsumerState<IosPlayerEpisodeRail> createState() =>
      _IosPlayerEpisodeRailState();
}

class _IosPlayerEpisodeRailState extends ConsumerState<IosPlayerEpisodeRail> {
  final _scrollController = ScrollController();
  Future<MediaSource>? _sourceFuture;
  String? _sourceId;
  bool _scrolledToCurrent = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<MediaSource> _sourceFor(String sourceId) {
    if (_sourceFuture == null || _sourceId != sourceId) {
      _sourceId = sourceId;
      _sourceFuture = ref
          .read(sourceRepositoryProvider)
          .source(sourceId, includeCounts: false);
    }
    return _sourceFuture!;
  }

  void _scrollToCurrent(double cardWidth, double leftPadding) {
    if (_scrolledToCurrent) return;
    _scrolledToCurrent = true;
    final index = widget.items.indexWhere(
      (item) => item.identity == widget.currentIdentity,
    );
    if (index <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target = leftPadding + index * (cardWidth + 12) - leftPadding;
      _scrollController.jumpTo(
        target.clamp(0.0, position.maxScrollExtent).toDouble(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final landscape = media.size.width > media.size.height;
    final cardWidth = landscape
        ? 152.0
        : math.min(156.0, media.size.width * .4);
    final thumbHeight = cardWidth * 9 / 16;
    _scrollToCurrent(cardWidth, 16 + media.padding.left);
    final sourceId = widget.items.isEmpty
        ? ''
        : widget.items.first.identity.sourceId;
    return Container(
      key: const ValueKey('ios-player-episode-rail'),
      padding: EdgeInsets.only(top: 36, bottom: media.padding.bottom + 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xB8000000), Color(0xE6000000)],
          stops: [0, .45, 1],
        ),
      ),
      child: SizedBox(
        height: thumbHeight + 48,
        child: FutureBuilder<MediaSource>(
          future: _sourceFor(sourceId),
          builder: (context, snapshot) {
            final source = snapshot.data;
            return ListView.separated(
              key: const PageStorageKey<String>('ios-player-episode-rail-list'),
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16 + media.padding.left,
                0,
                16 + media.padding.right,
                0,
              ),
              itemCount: widget.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                return _IosDirectoryCard(
                  item: item,
                  source: source,
                  width: cardWidth,
                  thumbHeight: thumbHeight,
                  selected: item.identity == widget.currentIdentity,
                  onTap: () => widget.onSelect(item),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _IosDirectoryCard extends ConsumerWidget {
  const _IosDirectoryCard({
    required this.item,
    required this.source,
    required this.width,
    required this.thumbHeight,
    required this.selected,
    required this.onTap,
  });

  final IndexedMedia item;
  final MediaSource? source;
  final double width;
  final double thumbHeight;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(playbackRecordProvider(item.identity)).value;
    final watched = record?.watched ?? false;
    final progress = watched
        ? 1.0
        : record != null && record.duration.inMilliseconds > 0
        ? record.progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final primary = iosDirectoryPrimaryLabel(item);
    final secondary = iosDirectorySecondaryLabel(item);
    final placeholder = _placeholder(item);
    return Semantics(
      button: true,
      selected: selected,
      label: secondary == null ? primary : '$primary，$secondary',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('ios-player-directory-item-${item.identity.localId}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                width: width,
                height: thumbHeight,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: selected ? iosPlayerAccent : const Color(0x26FFFFFF),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: selected
                      ? const [
                          BoxShadow(
                            color: Color(0x40000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (source != null)
                        LocalMediaArtwork(
                          source: source!,
                          item: item,
                          backdrop: true,
                          fit: BoxFit.cover,
                          minimumDecodeWidth: 256,
                          placeholder: placeholder,
                        )
                      else
                        placeholder,
                      if (progress > 0 && !watched)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            widthFactor: progress,
                            child: const SizedBox(
                              height: 3,
                              child: ColoredBox(color: iosPlayerAccent),
                            ),
                          ),
                        ),
                      if (selected)
                        Positioned(
                          left: 6,
                          bottom: 6,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: const Color(0x99000000),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              CupertinoIcons.waveform,
                              size: 14,
                              color: CupertinoColors.white,
                            ),
                          ),
                        ),
                      if (watched)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: const BoxDecoration(
                              color: CupertinoColors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x38000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              CupertinoIcons.checkmark,
                              size: 11,
                              color: Color(0xFF141416),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                primary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: CupertinoColors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
              if (secondary != null && secondary.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  secondary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: CupertinoColors.white.withValues(alpha: .58),
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(IndexedMedia item) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2C2B2F), Color(0xFF141416)],
      ),
    ),
    child: Center(
      child: Icon(
        item.type == 'episode' ? CupertinoIcons.tv : CupertinoIcons.film,
        size: 26,
        color: const Color(0x59FFFFFF),
      ),
    ),
  );
}
