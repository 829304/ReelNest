import 'package:flutter/material.dart';

import '../../../domain/media_source.dart';
import '../../../player/video_engine.dart';
import '../../../player/video_playback_stats.dart';
import '../../../player/video_tracks.dart';
import '../application/playback_session.dart';
import '../domain/video_display_settings.dart';
import 'player_realtime_stats_panel.dart';
import 'player_visuals.dart';
import 'player_info_fields.dart';

/// Desktop playback inspector. It only renders metadata
/// already available to the shared playback session; unavailable values stay
/// explicit instead of being inferred from a filename or stream URL.
class PlayerPlaybackInfoOverlay extends StatefulWidget {
  const PlayerPlaybackInfoOverlay({
    required this.session,
    required this.palette,
    required this.onDismiss,
    super.key,
  });

  final PlaybackSession session;
  final PlayerPalette palette;
  final VoidCallback onDismiss;

  @override
  State<PlayerPlaybackInfoOverlay> createState() =>
      _PlayerPlaybackInfoOverlayState();
}

class _PlayerPlaybackInfoOverlayState extends State<PlayerPlaybackInfoOverlay> {
  late Future<MediaSource?> _source;
  MediaIdentity? _sourceIdentity;
  late final VideoStatsSampler _statsSampler;
  VideoEngine? _statsEngine;
  Object? _statsResourceKey;

  @override
  void initState() {
    super.initState();
    _syncSource();
    _statsSampler = VideoStatsSampler();
    widget.session.addListener(_handleSessionChange);
    widget.session.timeline.addListener(_onClock);
    _syncStatsBinding();
  }

  @override
  void didUpdateWidget(covariant PlayerPlaybackInfoOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session == widget.session) return;
    oldWidget.session.timeline.removeListener(_onClock);
    oldWidget.session.removeListener(_handleSessionChange);
    widget.session.addListener(_handleSessionChange);
    widget.session.timeline.addListener(_onClock);
    _sourceIdentity = null;
    _syncSource();
    _syncStatsBinding();
  }

  @override
  void dispose() {
    widget.session.timeline.removeListener(_onClock);
    widget.session.removeListener(_handleSessionChange);
    _statsSampler.dispose();
    super.dispose();
  }

  Future<MediaSource?> _loadSource() {
    final item = widget.session.item;
    if (item == null || widget.session.transient) return Future.value();
    return widget.session.sources.source(
      item.identity.sourceId,
      includeCounts: false,
    );
  }

  // Ignore position ticks. Only fields visible in the inspector affect layout.
  Object? _clockFields;
  void _onClock() {
    final clock = widget.session.clock;
    final fields = (
      clock.playing,
      clock.buffering,
      clock.duration,
      clock.volume,
      clock.rate,
    );
    if (fields != _clockFields) setState(() => _clockFields = fields);
  }

  void _handleSessionChange() {
    _syncSource();
    _syncStatsBinding();
  }

  void _syncSource() {
    final identity = widget.session.item?.identity;
    if (_sourceIdentity == identity && _sourceIdentity != null) return;
    _sourceIdentity = identity;
    _source = _loadSource();
  }

  void _syncStatsBinding() {
    final session = widget.session;
    final engine =
        session.loading || session.error != null || session.item == null
        ? null
        : session.engine;
    final resourceKey = engine == null ? null : session.item;
    if (identical(engine, _statsEngine) &&
        identical(resourceKey, _statsResourceKey)) {
      return;
    }
    _statsEngine = engine;
    _statsResourceKey = resourceKey;
    _statsSampler.bind(engine, resourceKey: resourceKey);
  }

  bool _media = false;
  Widget _row(String title, IconData icon, String value) =>
      playerInfoRow(widget.palette, title, icon, value);

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final compact = MediaQuery.sizeOf(context).width < 560;
    return Semantics(
      key: const ValueKey('player-playback-info'),
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: '播放信息',
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            key: const ValueKey('dismiss-player-playback-info'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: ColoredBox(color: Colors.black.withValues(alpha: .10)),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.all(compact ? 10 : 20),
              child: Align(
                alignment: compact ? Alignment.center : Alignment.centerRight,
                child: PlayerPanelEntrance(
                  fromRight: !compact,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 426,
                        maxHeight: 680,
                      ),
                      child: PlayerPanelSurface(
                        palette: palette,
                        liveMaterial: true,
                        radius: 24,
                        shadowRadius: 24,
                        shadowOffset: const Offset(0, 10),
                        child: AnimatedBuilder(
                          animation: Listenable.merge([
                            widget.session,
                            widget.session.tracks,
                            widget.session.precision,
                          ]),
                          builder: (context, _) => _content(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    final session = widget.session;
    final palette = widget.palette;
    final item = session.item;
    if (item == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      '播放信息',
                      style: TextStyle(
                        color: palette.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 20,
                      ),
                    ),
                    Text(
                      item.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              PlayerPanelClose(
                palette: palette,
                tooltip: '关闭播放信息',
                onPressed: widget.onDismiss,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.choiceFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                for (final media in [false, true])
                  Expanded(
                    child: Semantics(
                      selected: media == _media,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                          backgroundColor: media == _media
                              ? (palette.lightContent
                                    ? palette.divider
                                    : Colors.white)
                              : Colors.transparent,
                          foregroundColor: media == _media
                              ? palette.primary
                              : palette.secondary,
                          textStyle: Theme.of(context).textTheme.labelLarge!
                              .copyWith(
                                fontSize: 13,
                                fontWeight: media == _media
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                        onPressed: () => setState(() => _media = media),
                        child: Text(media ? '媒体信息' : '实时统计'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            key: ValueKey(_media),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: _media
                ? _metadata(session, item)
                : ValueListenableBuilder<VideoPlaybackStats>(
                    valueListenable: _statsSampler,
                    builder: (context, stats, _) => PlayerRealtimeStatsPanel(
                      stats: stats,
                      loading: session.loading,
                      buffering: session.clock.buffering,
                      playing: session.clock.playing,
                      available:
                          session.engine != null && session.error == null,
                      palette: palette,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _metadata(PlaybackSession session, IndexedMedia item) {
    final remote = item.remote;
    final tracks = session.tracks.value;
    final loop = session.precision.value.loop;
    return Column(
      spacing: 12,
      children: [
        playerInfoGroup(widget.palette, [
          _sourceRow(),
          _row('类型', Icons.movie_outlined, _typeName(item.type)),
          _row(
            '时长',
            Icons.schedule_rounded,
            _formatDuration(session.clock.duration),
          ),
          _row(
            '文件大小',
            Icons.storage_rounded,
            item.bytes > 0 ? formatPlayerBytes(item.bytes) : '未知',
          ),
          _row(
            '封装 / 码率',
            Icons.data_object_rounded,
            _containerAndBitrate(
              container: remote?.container,
              bitrate: remote?.bitrate,
            ),
          ),
        ]),
        playerInfoGroup(widget.palette, [
          _row('分辨率', Icons.aspect_ratio_rounded, _clean(remote?.resolution)),
          _row('视频编码', Icons.videocam_outlined, _clean(remote?.videoCodec)),
          _row('音频编码', Icons.graphic_eq_rounded, _clean(remote?.audioCodec)),
          _row('当前清晰度', Icons.hd_outlined, session.quality.label),
          _row(
            '当前音轨',
            Icons.volume_up_outlined,
            _selectedTrack(tracks.audio, tracks.audioId, '自动'),
          ),
          _row(
            '当前字幕',
            Icons.subtitles_outlined,
            _selectedTrack(tracks.subtitles, tracks.subtitleId, '关闭'),
          ),
        ]),
        playerInfoGroup(widget.palette, [
          _row('播放状态', Icons.tune_rounded, _playbackState(session)),
          _row(
            '循环',
            Icons.repeat_rounded,
            _loopText(loop.loopCurrentItem, loop.start, loop.end),
          ),
        ]),
      ],
    );
  }

  Widget _sourceRow() {
    if (widget.session.transient) {
      return _row(
        '来源',
        Icons.source_outlined,
        widget.session.filePath == null ? '网络串流' : '临时文件',
      );
    }
    return FutureBuilder<MediaSource?>(
      future: _source,
      builder: (context, snapshot) {
        final source = snapshot.data;
        final value = snapshot.hasError
            ? '未知来源'
            : source == null
            ? '正在读取…'
            : '${source.name} · ${source.kind.label}';
        return _row('来源', Icons.source_outlined, value);
      },
    );
  }

  String _selectedTrack(List<VideoTrack> tracks, int? id, String fallback) {
    for (final track in tracks) {
      if (track.id == id || track.selected) return track.displayName;
    }
    return fallback;
  }

  String _clean(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? '未知' : text;
  }

  String _typeName(String type) => switch (type) {
    'movie' => '电影',
    'episode' => '剧集',
    'video' => '视频',
    _ => type.isEmpty ? '视频' : type,
  };

  String _formatRate(double value) {
    if ((value - value.round()).abs() < .001) {
      return '${value.round()}x';
    }
    return '${value.toStringAsFixed(2)}x';
  }

  String _containerAndBitrate({String? container, int? bitrate}) {
    final values = <String>[];
    final cleanContainer = container?.trim();
    if (cleanContainer?.isNotEmpty == true) {
      values.add(cleanContainer!.toUpperCase());
    }
    if (bitrate != null && bitrate > 0) {
      values.add('${(bitrate / 1000000).toStringAsFixed(1)} Mbps');
    }
    return values.isEmpty ? '未知' : values.join(' · ');
  }

  String _loopText(bool current, Duration? start, Duration? end) {
    final values = <String>[];
    if (current) values.add('单片循环');
    if (start != null) {
      values.add(
        end == null
            ? 'A 点 ${_formatDuration(start)}'
            : 'A-B ${_formatDuration(start)} - ${_formatDuration(end)}',
      );
    }
    return values.isEmpty ? '关闭' : values.join(' · ');
  }

  String _playbackState(PlaybackSession session) {
    final values = <String>[
      _formatRate(session.clock.rate),
      '音量 ${session.clock.volume.round()}%',
    ];
    final display = session.displaySettings;
    if (display.aspectOverride != VideoAspectOverride.source) {
      values.add(display.aspectOverride.displayName);
    }
    if (display.cropMode != VideoCropMode.none) {
      values.add('裁切 ${display.cropMode.displayName}');
    }
    if (display.deinterlaceMode != VideoDeinterlaceMode.off) {
      values.add(display.deinterlaceMode.displayName);
    }
    if (display.rotationMode != VideoRotationMode.source) {
      values.add(display.rotationMode.displayName);
    }
    return values.join(' · ');
  }

  String _formatDuration(Duration value) {
    if (value < Duration.zero) return '--:--';
    final total = value.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}'
        : '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}
