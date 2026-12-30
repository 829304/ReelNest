import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../application/music_providers.dart';
import 'music_artwork.dart';
import 'music_player_page.dart';
import 'music_seek_bar.dart';

class MusicMiniPlayerBar extends ConsumerWidget {
  const MusicMiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Queue and track objects are immutable. Keep clock ticks out of the
    // artwork, controls and queue lookups, including hasNext/hasPrevious.
    ref.watch(
      musicPlaybackProvider.select(
        (s) => (
          s.current,
          s.queue,
          s.playing,
          s.loading,
          s.error,
          s.volume,
          s.repeatMode,
          s.shuffle,
          s.canShuffleNext,
          s.canShufflePrevious,
        ),
      ),
    );
    final state = ref.read(musicPlaybackProvider);
    final track = state.current;
    if (track == null) return const SizedBox.shrink();
    final palette = SourceSheetPalette.of(context);
    final controller = ref.read(musicPlaybackProvider.notifier);
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.35;
        final showInfo = constraints.maxWidth >= (largeText ? 680 : 560);
        final showTimes = constraints.maxWidth >= (largeText ? 660 : 460);
        final showUtilities = constraints.maxWidth >= (largeText ? 950 : 760);
        return Semantics(
          container: true,
          label: '音乐播放器，${track.title}',
          child: Container(
            key: const ValueKey('music-mini-player'),
            height: largeText ? 84 : 72,
            padding: EdgeInsets.symmetric(
              horizontal: constraints.maxWidth < 350 ? 4 : 13,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color.alphaBlend(
                    palette.accent.withValues(alpha: .07),
                    palette.card,
                  ),
                  palette.card,
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: palette.border, width: .8),
              boxShadow: [
                BoxShadow(
                  color: palette.shadow.withValues(
                    alpha: palette.dark ? .30 : .12,
                  ),
                  blurRadius: 26,
                  spreadRadius: -7,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 46,
                  child: Tooltip(
                    message: '展开音乐播放器',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => showMusicPlayer(context),
                      child: MusicTrackArtwork(track: track, borderRadius: 10),
                    ),
                  ),
                ),
                if (showInfo) ...[
                  const SizedBox(width: 11),
                  SizedBox(
                    width: constraints.maxWidth >= 900 ? 180 : 132,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: state.error == null
                                ? palette.text
                                : Theme.of(context).colorScheme.error,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          state.error ?? track.displayArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: state.error == null
                                ? palette.secondary
                                : Theme.of(context).colorScheme.error,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                if (showUtilities)
                  _MiniIconButton(
                    tooltip: state.shuffle ? '关闭随机播放' : '随机播放',
                    icon: Icons.shuffle_rounded,
                    active: state.shuffle,
                    onPressed: () => unawaited(controller.toggleShuffle()),
                  ),
                _MiniIconButton(
                  tooltip: '上一首',
                  icon: Icons.skip_previous_rounded,
                  enabled: state.hasPrevious,
                  onPressed: () => unawaited(controller.previous()),
                ),
                const SizedBox(width: 4),
                _PlayButton(
                  loading: state.loading,
                  playing: state.playing,
                  palette: palette,
                  onPressed: () => unawaited(controller.togglePlayback()),
                ),
                const SizedBox(width: 4),
                _MiniIconButton(
                  tooltip: '下一首',
                  icon: Icons.skip_next_rounded,
                  enabled: state.hasNext,
                  onPressed: () => unawaited(controller.next()),
                ),
                if (showUtilities)
                  _MiniIconButton(
                    tooltip: switch (state.repeatMode) {
                      MusicRepeatMode.off => '开启列表循环',
                      MusicRepeatMode.all => '开启单曲循环',
                      MusicRepeatMode.one => '关闭循环',
                    },
                    icon: state.repeatMode == MusicRepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    active: state.repeatMode != MusicRepeatMode.off,
                    onPressed: () => unawaited(controller.cycleRepeat()),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: RepaintBoundary(
                    child: Consumer(
                      builder: (context, ref, _) {
                        final clock = ref.watch(
                          musicPlaybackProvider.select(
                            (s) => (position: s.position, duration: s.duration),
                          ),
                        );
                        return MusicSeekBar(
                          sliderKey: const ValueKey('music-progress'),
                          identity: track.identity,
                          position: clock.position,
                          duration: clock.duration,
                          enabled: !state.loading && state.error == null,
                          onSeek: controller.seek,
                          layout: (slider, position) => Row(
                            children: [
                              if (showTimes)
                                Text(
                                  musicTime(position),
                                  style: _timeStyle(palette),
                                ),
                              if (showTimes) const SizedBox(width: 7),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 3,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 12,
                                    ),
                                    activeTrackColor: palette.selectedTint,
                                    inactiveTrackColor: palette.control,
                                    thumbColor: palette.selectedTint,
                                  ),
                                  child: slider,
                                ),
                              ),
                              if (showTimes) const SizedBox(width: 7),
                              if (showTimes)
                                Text(
                                  musicTime(clock.duration),
                                  style: _timeStyle(palette),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (showUtilities) ...[
                  const SizedBox(width: 9),
                  const SizedBox(width: 3),
                  Icon(
                    state.volume == 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 17,
                    color: palette.secondary,
                  ),
                  SizedBox(
                    width: 76,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 4,
                        ),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: palette.secondary,
                        inactiveTrackColor: palette.control,
                        thumbColor: palette.secondary,
                      ),
                      child: Slider(
                        key: const ValueKey('music-volume'),
                        value: state.volume,
                        onChanged: (value) =>
                            unawaited(controller.setVolume(value)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 3),
                const _QueueButton(),
                _MiniIconButton(
                  tooltip: '关闭播放器',
                  icon: Icons.close_rounded,
                  onPressed: () => unawaited(controller.stop()),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  TextStyle _timeStyle(SourceSheetPalette palette) => TextStyle(
    color: palette.secondary,
    fontSize: 10,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.enabled = true,
    this.active = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool enabled, active;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: enabled ? onPressed : null,
        icon: Icon(icon, size: 18),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size.square(32),
          maximumSize: const Size.square(32),
          padding: EdgeInsets.zero,
          foregroundColor: active ? palette.selectedTint : palette.secondary,
          backgroundColor: active
              ? palette.selectedTint.withValues(alpha: .11)
              : Colors.transparent,
          disabledForegroundColor: palette.secondary.withValues(alpha: .34),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.loading,
    required this.playing,
    required this.palette,
    required this.onPressed,
  });
  final bool loading, playing;
  final SourceSheetPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: playing ? '暂停' : '播放',
    child: IconButton(
      key: const ValueKey('music-play-pause'),
      onPressed: loading ? null : onPressed,
      icon: loading
          ? const SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 21,
            ),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
        minimumSize: const Size.square(38),
        maximumSize: const Size.square(38),
        foregroundColor: palette.onAccent,
        disabledForegroundColor: Colors.white.withValues(alpha: .74),
        backgroundColor: palette.selectedTint,
        disabledBackgroundColor: palette.selectedTint.withValues(alpha: .72),
        shadowColor: palette.selectedTint.withValues(alpha: .28),
        elevation: 2,
      ),
    ),
  );
}

class _QueueButton extends StatefulWidget {
  const _QueueButton();
  @override
  State<_QueueButton> createState() => _QueueButtonState();
}

class _QueueButtonState extends State<_QueueButton> {
  final _portal = OverlayPortalController();
  void _toggle() {
    setState(_portal.toggle);
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) {
      final size = MediaQuery.sizeOf(context);
      final palette = SourceSheetPalette.of(context);
      return Positioned(
        right: 24,
        bottom: 112,
        width: (size.width - 48).clamp(0, 390),
        height: (size.height - 148).clamp(0, 524),
        child: TapRegion(
          groupId: this,
          onTapOutside: (_) => _toggle(),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _toggle,
            },
            child: Focus(
              autofocus: true,
              child: Material(
                key: const ValueKey('music-queue-panel'),
                color: palette.card,
                elevation: 6,
                shadowColor: Colors.black38,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: palette.border),
                  borderRadius: BorderRadius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '播放队列',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: '收起播放队列',
                            onPressed: _toggle,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ],
                      ),
                      const Expanded(child: MusicQueueList()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    child: TapRegion(
      groupId: this,
      child: _MiniIconButton(
        tooltip: '播放队列',
        icon: Icons.queue_music_rounded,
        active: _portal.isShowing,
        onPressed: _toggle,
      ),
    ),
  );
}
