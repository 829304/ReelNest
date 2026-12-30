import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/widgets/visible_rotation.dart';
import '../../../../ui/theme/source_sheet_palette.dart';
import '../../../music/application/music_providers.dart';
import '../../../music/domain/music_library.dart';
import '../../../music/presentation/music_artwork.dart';
import '../../domain/home_music.dart';

class HomeMusicModule extends ConsumerWidget {
  const HomeMusicModule({required this.board, required this.recent, super.key});
  final HomeMusicBoard board;
  final bool recent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = recent ? board.recent : board.recommended;
    if (tracks.isEmpty) return const SizedBox.shrink();
    final palette = SourceSheetPalette.of(context);
    final colors = recent
        ? const [Color(0xFF36BFFA), Color(0xFF2E90FA)]
        : const [Color(0xFFFF5C8A), Color(0xFF9D7DF5)];
    void play(MusicTrack track, [List<MusicTrack>? queue]) =>
        ref.read(musicPlaybackProvider.notifier).play(track, queue: queue);
    Future<void> listen(MusicTrack track) async {
      final player = ref.read(musicPlaybackProvider.notifier);
      final current = ref.read(musicPlaybackProvider);
      if (current.current?.identity == track.identity &&
          current.error == null) {
        if (!current.playing && !current.loading) await player.togglePlayback();
        return;
      }
      await player.play(track);
      if (!context.mounted ||
          track.listeningProgress <= 0 ||
          track.listeningProgress >= .98) {
        return;
      }
      if (ref.read(musicPlaybackProvider).current?.identity == track.identity) {
        await player.seek(track.listeningPosition);
      }
    }

    void openLibrary() {
      final remote = tracks.every((track) => track.remote);
      context.go(
        remote
            ? Uri(
                pathSegments: [
                  '',
                  'sources',
                  tracks.first.identity.sourceId,
                  'music',
                ],
                queryParameters: recent ? {'section': 'recent'} : null,
              ).toString()
            : '/music/${recent ? 'recent' : 'songs'}',
      );
    }

    final content = recent
        ? _RecentMusicRail(tracks: tracks, onPlay: listen)
        : _MusicRecommendation(
            tracks: tracks,
            mixes: board.mixes,
            onPlay: play,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 5,
              height: 20,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                gradient: LinearGradient(colors: colors),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                recent ? '继续听' : '音乐推荐',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              key: ValueKey(recent ? 'home-more-listening' : 'home-more-music'),
              onPressed: openLibrary,
              style: TextButton.styleFrom(foregroundColor: palette.secondary),
              child: Text(recent ? '查看全部 ›' : '进入音乐 ›'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        content,
      ],
    );
  }
}

class _MusicRecommendation extends StatelessWidget {
  const _MusicRecommendation({
    required this.tracks,
    required this.mixes,
    required this.onPlay,
  });
  final List<MusicTrack> tracks;
  final List<HomeMusicMix> mixes;
  final void Function(MusicTrack, List<MusicTrack>) onPlay;

  @override
  Widget build(BuildContext context) {
    final list = Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '今日推荐',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text('${tracks.length} 首'),
              ],
            ),
          ),
          SizedBox(
            height: 220,
            child: ListView.builder(
              primary: false,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return _MusicPlayRow(
                  track: track,
                  onPlay: () => onPlay(track, tracks),
                );
              },
            ),
          ),
        ],
      ),
    );
    final rail = Column(
      children: [
        for (final mix in mixes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: _MusicPlayRow(
                track: mix.tracks.first,
                title: mix.name,
                subtitle: '${mix.tracks.length} 首 · 每日换新',
                onPlay: () => onPlay(mix.tracks.first, mix.tracks),
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 590 ||
            MediaQuery.textScalerOf(context).scale(13) > 19.5) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [list, const SizedBox(height: 12), rail],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: list),
            const SizedBox(width: 16),
            Expanded(child: rail),
          ],
        );
      },
    );
  }
}

class _RecentMusicRail extends StatefulWidget {
  const _RecentMusicRail({required this.tracks, required this.onPlay});
  final List<MusicTrack> tracks;
  final ValueChanged<MusicTrack> onPlay;

  @override
  State<_RecentMusicRail> createState() => _RecentMusicRailState();
}

class _RecentMusicRailState extends State<_RecentMusicRail>
    with WidgetsBindingObserver, VisibleRotation<_RecentMusicRail> {
  static const _cardWidth = 146.0, _gap = 18.0;
  final _scroll = ScrollController();
  final _edges = ValueNotifier((previous: false, next: true));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateEdges);
  }

  void _updateEdges() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final position = _scroll.position;
    _edges.value = (
      previous: position.extentBefore > .5,
      next: position.extentAfter > .5,
    );
  }

  bool _hovered = false, _focused = false, _pressed = false;

  @override
  Duration get rotationInterval => const Duration(milliseconds: 4800);
  @override
  void advanceRotation() {
    if (_hovered ||
        _focused ||
        _pressed ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions ||
        _scroll.position.maxScrollExtent <= 0) {
      return;
    }
    final current = _scroll.offset;
    _move(
      current >= _scroll.position.maxScrollExtent - .5
          ? 0
          : current + _cardWidth + _gap,
    );
  }

  void _move(double offset) {
    final target = offset.clamp(0.0, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _edges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    syncRotation(enabled: widget.tracks.length > 1);
    return SizedBox(
      height:
          196.0 +
          (MediaQuery.textScalerOf(context).scale(1) - 1)
                  .clamp(0, 1)
                  .toDouble() *
              36,
      child: Focus(
        skipTraversal: true,
        onFocusChange: (value) => _focused = value,
        child: MouseRegion(
          onEnter: (_) => _hovered = true,
          onExit: (_) => _hovered = false,
          child: Listener(
            onPointerDown: (_) => _pressed = true,
            onPointerUp: (_) => _pressed = false,
            onPointerCancel: (_) => _pressed = false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final behavior = ScrollConfiguration.of(context);
                final maxOffset =
                    (_cardWidth + _gap) * widget.tracks.length -
                    _gap -
                    constraints.maxWidth;
                return Stack(
                  children: [
                    ScrollConfiguration(
                      behavior: behavior.copyWith(
                        scrollbars: false,
                        dragDevices: {
                          ...behavior.dragDevices,
                          PointerDeviceKind.mouse,
                        },
                      ),
                      child: NotificationListener<ScrollMetricsNotification>(
                        onNotification: (n) {
                          if (n.depth == 0) _updateEdges();
                          return false;
                        },
                        child: _cards(),
                      ),
                    ),
                    if (maxOffset > 0)
                      ValueListenableBuilder(
                        valueListenable: _edges,
                        builder: (context, edges, _) {
                          return Stack(
                            children: [
                              if (edges.previous)
                                _pageControl(
                                  alignment: Alignment.centerLeft,
                                  icon: Icons.chevron_left,
                                  label: '上一页曲目',
                                  direction: -1,
                                ),
                              if (edges.next)
                                _pageControl(
                                  alignment: Alignment.centerRight,
                                  icon: Icons.chevron_right,
                                  label: '下一页曲目',
                                  direction: 1,
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageControl({
    required Alignment alignment,
    required IconData icon,
    required String label,
    required int direction,
  }) => Align(
    alignment: alignment,
    child: IconButton.filledTonal(
      tooltip: label,
      icon: Icon(icon),
      onPressed: () =>
          _move(_scroll.offset + 3 * (_cardWidth + _gap) * direction),
    ),
  );

  Widget _cards() => ListView.separated(
    controller: _scroll,
    primary: false,
    scrollDirection: Axis.horizontal,
    itemCount: widget.tracks.length,
    separatorBuilder: (_, _) => const SizedBox(width: _gap),
    itemBuilder: (context, i) {
      final track = widget.tracks[i];
      return SizedBox(
        width: _cardWidth,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: () => widget.onPlay(track),
            borderRadius: BorderRadius.circular(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.square(
                  dimension: _cardWidth,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MusicTrackArtwork(track: track),
                      if (track.listeningProgress > 0 &&
                          track.listeningProgress < .98)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: LinearProgressIndicator(
                            value: track.listeningProgress,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(2),
                            color: Colors.white,
                            backgroundColor: Colors.white38,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  track.displayArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class HomeMusicSearchRow extends ConsumerWidget {
  const HomeMusicSearchRow({required this.track, super.key});
  final MusicTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: _MusicPlayRow(
      track: track,
      onPlay: () => ref.read(musicPlaybackProvider.notifier).play(track),
    ),
  );
}

class _MusicPlayRow extends StatelessWidget {
  const _MusicPlayRow({
    required this.track,
    required this.onPlay,
    this.title,
    this.subtitle,
  });
  final MusicTrack track;
  final VoidCallback onPlay;
  final String? title, subtitle;

  @override
  Widget build(BuildContext context) {
    final label = title ?? track.title;
    return Semantics(
      button: true,
      label: '播放 $label',
      child: ListTile(
        leading: SizedBox.square(
          dimension: 44,
          child: MusicTrackArtwork(track: track, borderRadius: 8),
        ),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          subtitle ?? '${track.displayArtist} · ${track.displayAlbum}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.play_circle_outline),
        onTap: onPlay,
      ),
    );
  }
}
