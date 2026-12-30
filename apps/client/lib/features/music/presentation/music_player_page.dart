import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../application/music_providers.dart';
import '../domain/music_library.dart';
import '../domain/music_lyrics.dart';
import 'music_artwork.dart';
import 'music_seek_bar.dart';

final musicLyricsProvider = FutureProvider.autoDispose
    .family<List<MusicLyricLine>, MusicTrack>((ref, track) async {
      if (track.remote) return const [];
      final text = await ref.watch(musicRepositoryProvider).lyrics(track);
      return text == null ? const [] : parseMusicLyrics(text);
    });

Future<void> showMusicPlayer(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const Dialog.fullscreen(child: MusicPlayerPage()),
);

class MusicPlayerPage extends ConsumerStatefulWidget {
  const MusicPlayerPage({super.key});

  @override
  ConsumerState<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends ConsumerState<MusicPlayerPage> {
  bool _queue = false;

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(
      musicPlaybackProvider.select(
        (state) => (
          current: state.current,
          queue: state.queue,
          playing: state.playing,
          loading: state.loading,
          error: state.error,
          shuffle: state.shuffle,
          repeatMode: state.repeatMode,
          hasPrevious: state.hasPrevious,
          hasNext: state.hasNext,
        ),
      ),
    );
    final track = playback.current;
    final controller = ref.read(musicPlaybackProvider.notifier);
    final palette = SourceSheetPalette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Scaffold(
        backgroundColor: palette.page,
        appBar: AppBar(
          backgroundColor: palette.page,
          centerTitle: true,
          title: const Text('正在播放'),
          leading: IconButton(
            tooltip: '收起音乐播放器',
            icon: const Icon(Icons.expand_more),
            onPressed: () => Navigator.maybePop(context),
          ),
          actions: [
            IconButton(
              tooltip: _queue ? '歌词' : '播放队列',
              icon: Icon(_queue ? Icons.lyrics_outlined : Icons.queue_music),
              isSelected: _queue,
              onPressed: () => setState(() => _queue = !_queue),
            ),
          ],
        ),
        body: track == null
            ? const Center(child: Text('暂无播放曲目'))
            : SafeArea(
                child: LayoutBuilder(
                  builder: (context, size) {
                    final wide = size.maxWidth >= 740 && size.maxHeight >= 370;
                    final compact = !wide && size.maxHeight < 470;
                    final information = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: 360,
                              maxHeight: 360,
                            ),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  boxShadow: [
                                    BoxShadow(
                                      color: palette.shadow.withValues(
                                        alpha: .26,
                                      ),
                                      blurRadius: 36,
                                      offset: const Offset(0, 15),
                                    ),
                                  ],
                                ),
                                child: MusicTrackArtwork(
                                  track: track,
                                  borderRadius: 24,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          track.title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(
                          '${track.displayArtist} · ${track.displayAlbum}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (playback.error != null)
                          Text(
                            playback.error!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    );
                    final secondary = Material(
                      color: _queue ? palette.card : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        side: _queue
                            ? BorderSide(color: palette.border)
                            : BorderSide.none,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _queue
                          ? const MusicQueueList()
                          : _LyricsPane(
                              key: ValueKey(track.identity),
                              track: track,
                            ),
                    );
                    return Container(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: wide
                              ? const Alignment(-.55, -.3)
                              : Alignment.topCenter,
                          radius: .95,
                          colors: [
                            palette.accent.withValues(alpha: .22),
                            palette.page,
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                      child: Column(
                        children: [
                          Expanded(
                            child: wide
                                ? Row(
                                    children: [
                                      Expanded(
                                        child: Center(child: information),
                                      ),
                                      const SizedBox(width: 32),
                                      Expanded(child: secondary),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      if (compact)
                                        Row(
                                          children: [
                                            SizedBox.square(
                                              dimension: 55,
                                              child: MusicTrackArtwork(
                                                track: track,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    track.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 17,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                  Text(
                                                    playback.error ??
                                                        track.displayArtist,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: palette.secondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        )
                                      else
                                        Flexible(child: information),
                                      const SizedBox(height: 12),
                                      Expanded(child: secondary),
                                    ],
                                  ),
                          ),
                          Consumer(
                            builder: (context, ref, _) {
                              final clock = ref.watch(
                                musicPlaybackProvider.select(
                                  (state) => (
                                    position: state.position,
                                    duration: state.duration,
                                  ),
                                ),
                              );
                              return MusicSeekBar(
                                sliderKey: const ValueKey(
                                  'music-expanded-progress',
                                ),
                                identity: track.identity,
                                position: clock.position,
                                duration: clock.duration,
                                enabled:
                                    !playback.loading && playback.error == null,
                                onSeek: controller.seek,
                                layout: (slider, position) => Column(
                                  children: [
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        activeTrackColor: palette.accent,
                                        thumbColor: palette.accent,
                                        inactiveTrackColor: palette.border,
                                      ),
                                      child: slider,
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(musicTime(position)),
                                          Text(musicTime(clock.duration)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: '随机播放',
                                isSelected: playback.shuffle,
                                icon: const Icon(Icons.shuffle_rounded),
                                onPressed: controller.toggleShuffle,
                              ),
                              IconButton(
                                tooltip: '上一首',
                                icon: const Icon(Icons.skip_previous_rounded),
                                onPressed: playback.hasPrevious
                                    ? controller.previous
                                    : null,
                              ),
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  shape: const CircleBorder(),
                                  backgroundColor: palette.accent,
                                  foregroundColor: palette.onAccent,
                                ),
                                tooltip: playback.playing ? '暂停' : '播放',
                                icon: Icon(
                                  playback.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                                onPressed: playback.loading
                                    ? null
                                    : controller.togglePlayback,
                              ),
                              IconButton(
                                tooltip: '下一首',
                                icon: const Icon(Icons.skip_next_rounded),
                                onPressed: playback.hasNext
                                    ? controller.next
                                    : null,
                              ),
                              IconButton(
                                tooltip: '循环播放',
                                isSelected:
                                    playback.repeatMode != MusicRepeatMode.off,
                                icon: Icon(
                                  playback.repeatMode == MusicRepeatMode.one
                                      ? Icons.repeat_one
                                      : Icons.repeat,
                                ),
                                onPressed: controller.cycleRepeat,
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

class MusicQueueList extends ConsumerStatefulWidget {
  const MusicQueueList({super.key});
  @override
  ConsumerState<MusicQueueList> createState() => _MusicQueueListState();
}

class _MusicQueueListState extends ConsumerState<MusicQueueList> {
  final _scroll = ScrollController();
  (int, double)? _focus;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (queue, current) = ref.watch(
      musicPlaybackProvider.select(
        (state) => (state.queue, state.current?.identity),
      ),
    );
    final controller = ref.read(musicPlaybackProvider.notifier);
    final palette = SourceSheetPalette.of(context);
    if (queue.isEmpty) return const Center(child: Text('队列为空'));
    final active = queue.indexWhere((item) => item.identity == current);
    final height =
        64.0 +
        (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0, 1).toDouble() *
            42;
    final focus = (active, height);
    if (_focus != focus) {
      _focus = focus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _focus != focus || !_scroll.hasClients || active < 0) {
          return;
        }
        _scroll.jumpTo(
          (active * height - (_scroll.position.viewportDimension - height) / 2)
              .clamp(0.0, _scroll.position.maxScrollExtent),
        );
      });
    }
    return ListView.builder(
      key: const ValueKey('music-expanded-queue'),
      controller: _scroll,
      itemExtent: height,
      itemCount: queue.length,
      itemBuilder: (context, index) {
        final track = queue[index];
        return ListTile(
          key: ValueKey(track.identity),
          selected: active == index,
          tileColor: Colors.transparent,
          selectedColor: palette.accent,
          selectedTileColor: palette.accent.withValues(alpha: .13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: SizedBox.square(
            dimension: 36,
            child: MusicTrackArtwork(track: track, borderRadius: 7),
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            track.displayArtist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (track.duration != null &&
                  MediaQuery.textScalerOf(context).scale(1) < 1.5)
                Text(
                  musicTime(track.duration!),
                  style: TextStyle(color: palette.secondary, fontSize: 12),
                ),
              if (active == index)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.graphic_eq_rounded, color: palette.accent),
                )
              else
                IconButton(
                  tooltip: '从队列移除',
                  onPressed: () => controller.removeFromQueue(track),
                  icon: const Icon(Icons.close_rounded, size: 16),
                ),
            ],
          ),
          onTap: () => controller.play(track),
        );
      },
    );
  }
}

class _LyricsPane extends ConsumerStatefulWidget {
  const _LyricsPane({required this.track, super.key});
  final MusicTrack track;

  @override
  ConsumerState<_LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends ConsumerState<_LyricsPane> {
  final _scroll = ScrollController();
  int _active = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(musicLyricsProvider(widget.track))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('无法读取歌词')),
        data: (lines) {
          if (lines.isEmpty) {
            return Center(
              child: Text(
                widget.track.remote
                    ? '暂无歌词'
                    : '暂无歌词\n可将同名 .lrc 或 .txt 歌词文件放在歌曲旁边。',
                textAlign: TextAlign.center,
              ),
            );
          }
          final palette = SourceSheetPalette.of(context);
          final timed = lines.first.start != null;
          final active = timed
              ? ref.watch(
                  musicPlaybackProvider.select((playback) {
                    var low = 0, high = lines.length;
                    while (low < high) {
                      final middle = (low + high) ~/ 2;
                      if (lines[middle].start! <= playback.position) {
                        low = middle + 1;
                      } else {
                        high = middle;
                      }
                    }
                    return low - 1;
                  }),
                )
              : -1;
          final height = MediaQuery.textScalerOf(context).scale(24) * 2 + 20;
          if (timed && active != _active) {
            _active = active;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scroll.hasClients || active != _active) return;
              final offset =
                  (active * height -
                          (_scroll.position.viewportDimension - height) / 2)
                      .clamp(0.0, _scroll.position.maxScrollExtent);
              if (MediaQuery.disableAnimationsOf(context)) {
                _scroll.jumpTo(offset);
              } else {
                _scroll.animateTo(
                  offset,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                );
              }
            });
          }
          return ListView.builder(
            key: const ValueKey('music-lyrics'),
            controller: _scroll,
            itemExtent: timed ? height : null,
            itemCount: lines.length,
            itemBuilder: (_, i) {
              final start = lines[i].start;
              return ListTile(
                key: ValueKey('lyric-$i'),
                selected: i == active,
                tileColor: Colors.transparent,
                selectedTileColor: Colors.transparent,
                selectedColor: palette.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                title: Text(
                  lines[i].text,
                  maxLines: timed ? 2 : null,
                  overflow: timed ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: i == active
                        ? palette.accent
                        : timed
                        ? palette.secondary
                        : palette.text,
                    fontSize: i == active ? 23 : 20,
                    height: 1.24,
                    fontWeight: i == active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                onTap: start == null
                    ? null
                    : () =>
                          ref.read(musicPlaybackProvider.notifier).seek(start),
              );
            },
          );
        },
      );
}
