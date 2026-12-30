import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Colors, LinearGradient;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
import '../../../../platform/ios_orientation.dart';
import '../../../../player/video_engine.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/home_providers.dart';
import '../../../home/application/ios_movie_work.dart';
import '../../application/ios_playback_backend.dart';
import '../../application/playback_providers.dart';
import '../../application/playback_session.dart';
import 'ios_pip_overlay.dart';
import 'ios_playback_request.dart';
import 'ios_player_media_popovers.dart';
import 'ios_player_panels.dart';
import 'ios_player_popovers.dart';
import 'ios_player_episode_rail.dart';
import 'ios_player_markers.dart';
import 'ios_player_save_dialog.dart';
import 'ios_screenshot_sheet.dart';

export 'ios_playback_request.dart';

class IosPlayerInvalidPage extends StatelessWidget {
  const IosPlayerInvalidPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoPageScaffold(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: IosCircleIconButton(
                  key: const ValueKey('ios-player-invalid-back'),
                  icon: CupertinoIcons.chevron_back,
                  semanticLabel: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '播放地址无效',
                  style: IosText.headline(p).copyWith(color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Same formatting rules as the desktop network-speed HUD: null/unknown is
/// placeholder text, zero is a valid measurement.
String formatIosPlayerNetworkSpeed(int? bytesPerSecond) {
  if (bytesPerSecond == null) return '-- KB/s';
  final bytes = bytesPerSecond < 0 ? 0 : bytesPerSecond;
  if (bytes == 0) return '0 KB/s';
  const kilobyte = 1024;
  const megabyte = 1024 * 1024;
  if (bytes < 10 * kilobyte) {
    return '${(bytes / kilobyte).toStringAsFixed(1)} KB/s';
  }
  if (bytes < megabyte) {
    return '${(bytes / kilobyte).floor()} KB/s';
  }
  return '${(bytes / megabyte).toStringAsFixed(1)} MB/s';
}

bool shouldShowIosNetworkSpeed({
  required bool remoteMedia,
  required bool localFile,
  required bool loading,
  required bool hasError,
  required bool controlsLocked,
  required bool controlsVisible,
  required bool playing,
}) =>
    remoteMedia &&
    !localFile &&
    !controlsLocked &&
    (controlsVisible || !playing || loading || hasError);

/// Surfaces session warnings that the desktop player shows in its control bar:
/// server writeback failures, rejected controls, episode transitions and cache
/// warnings. The open/playback failure overlay remains separate.
String? _playbackNotice(PlaybackSession? session) {
  if (session == null) return null;
  for (final message in [
    session.syncError,
    session.controlError,
    session.transitionMessage,
    session.cacheWarning,
    session.saveError,
  ]) {
    if (message != null && message.trim().isNotEmpty) return message;
  }
  return null;
}

String _formatPlayerTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 359999);
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = seconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = rest.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

class IosPlayerPage extends ConsumerStatefulWidget {
  const IosPlayerPage({required this.request, this.backend, super.key});

  final IosPlaybackRequest request;

  /// Test injection point; the route always uses the shared iOS backend.
  final IosPlaybackCoordinator? backend;

  @override
  ConsumerState<IosPlayerPage> createState() => _IosPlayerPageState();
}

class _IosPlayerPageState extends ConsumerState<IosPlayerPage> {
  late final IosPlaybackCoordinator _backend;
  StreamSubscription<MediaIdentity>? _checkpointSub;
  PlaybackSession? _session;

  bool _starting = true;
  String? _openError;
  bool _closing = false;
  bool _closedByPage = false;
  bool _handedOffToPip = false;

  bool _controlsVisible = true;
  Timer? _hideTimer;
  Timer? _hudTimer;
  String? _hudText;
  String? _hudDetail;
  double? _hudProgress;
  bool _locked = false;
  double _brightness = 1.0;

  bool _dragging = false;
  bool _dragHorizontal = false;
  bool _dragVertical = false;
  bool _dragLeft = false;
  bool _progressDragging = false;
  Offset? _dragStart;
  Duration _dragStartPosition = Duration.zero;
  double _dragStartVolume = 80;
  double _dragStartBrightness = 1.0;
  double? _dragVolume;
  double _dragWidth = 1;
  double _dragHeight = 1;
  Duration? _seekPreview;
  Offset? _doubleTapOffset;
  bool _wasPlaying = false;
  bool _wasLoading = false;
  bool _wasBuffering = false;
  bool _episodeRailOpen = false;
  int _closeRequestsSeen = 0;
  int _lastRenderedSecond = -1;
  double _lastRenderedRate = 1;
  final _chaptersAnchorKey = GlobalKey();
  final _displayModeAnchorKey = GlobalKey();
  final _speedAnchorKey = GlobalKey();
  final _audioAnchorKey = GlobalKey();
  final _subtitlesAnchorKey = GlobalKey();
  final _settingsAnchorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(allowIosPlayerRotation());
    ref.read(iosPipControllerProvider.notifier).clear();
    _backend = widget.backend ?? ref.read(iosPlaybackBackendProvider);
    _checkpointSub = _backend.checkpointChanges.listen(_onCheckpoint);
    _backend.sessionListenable.addListener(_onBackendSessionChanged);
    _onBackendSessionChanged();
    unawaited(_startPlayback(initial: true));
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    _checkpointSub?.cancel();
    _backend.sessionListenable.removeListener(_onBackendSessionChanged);
    final session = _session;
    if (session != null) {
      session.removeListener(_onSessionChanged);
      session.timeline.removeListener(_onTimelineChanged);
      session.closeRequests.removeListener(_onEndClose);
    }
    if (!_closedByPage) {
      unawaited(_backend.close());
    }
    unawaited(lockIosPortrait());
    super.dispose();
  }

  bool _ready(PlaybackSession? session) =>
      session != null &&
      session.engine != null &&
      !session.loading &&
      session.error == null;

  Future<void> _startPlayback({bool initial = false}) async {
    if (!mounted || (!initial && _starting)) return;
    setState(() {
      _starting = true;
      _openError = null;
    });
    try {
      await _backend.open(
        widget.request.identity,
        waitForSurface: _waitForSurface,
        startAt: widget.request.startAt,
        source: widget.request.source,
      );
      if (!mounted) return;
      setState(() => _starting = false);
      _onBackendSessionChanged();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _openError = error is SourceFailure ? error.message : '无法打开播放器，请稍后重试。';
      });
    }
  }

  Future<void> _waitForSurface() async {
    if (!mounted) throw StateError('Player surface detached');
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) throw StateError('Player surface detached');
  }

  void _onBackendSessionChanged() {
    final next = _backend.session;
    if (!identical(next, _session)) {
      final previous = _session;
      if (previous != null) {
        previous.removeListener(_onSessionChanged);
        previous.timeline.removeListener(_onTimelineChanged);
        previous.closeRequests.removeListener(_onEndClose);
      }
      _session = next;
      if (next != null) {
        next.addListener(_onSessionChanged);
        next.timeline.addListener(_onTimelineChanged);
        next.closeRequests.addListener(_onEndClose);
        _closeRequestsSeen = next.closeRequests.value;
      }
      _wasPlaying = next?.clock.playing ?? false;
      _wasLoading = next?.loading ?? false;
      _wasBuffering = next?.clock.buffering ?? false;
      _lastRenderedSecond = -1;
      _lastRenderedRate = next?.clock.rate ?? 1;
    }
    if (mounted) {
      setState(() {});
      final session = _session;
      if (session != null &&
          !session.loading &&
          session.error == null &&
          !_locked) {
        _showControls();
      }
    }
  }

  void _onSessionChanged() {
    final session = _session;
    if (!mounted || session == null) return;
    final playing = session.clock.playing;
    final loading = session.loading;
    _wasBuffering = session.clock.buffering;
    if (loading != _wasLoading) {
      _wasLoading = loading;
      if (loading || session.error != null) {
        _showControls(autoHide: false);
      }
    }
    if (playing && !_wasPlaying && !_locked) {
      _showControls();
    }
    _wasPlaying = playing;
    setState(() {});
  }

  /// Timeline ticks do not always notify the session itself. Refresh the
  /// play/pause controls on state transitions and the clock text once per
  /// visible second without rebuilding the video surface on every tick.
  void _onTimelineChanged() {
    final session = _session;
    if (!mounted || session == null) return;
    final playing = session.clock.playing;
    final loading = session.loading;
    final buffering = session.clock.buffering;
    if (playing != _wasPlaying ||
        loading != _wasLoading ||
        buffering != _wasBuffering) {
      _onSessionChanged();
      return;
    }
    final second = session.clock.position.inSeconds;
    if (second != _lastRenderedSecond) {
      _lastRenderedSecond = second;
      setState(() {});
      return;
    }
    final rate = session.clock.rate;
    if ((rate - _lastRenderedRate).abs() > .001) {
      _lastRenderedRate = rate;
      setState(() {});
    }
  }

  void _onEndClose() {
    final session = _session;
    if (session == null) return;
    final value = session.closeRequests.value;
    if (value == _closeRequestsSeen) return;
    _closeRequestsSeen = value;
    unawaited(_requestClose());
  }

  void _onCheckpoint(MediaIdentity id) {
    if (!mounted) return;
    ref.read(playbackCheckpointProvider.notifier).refresh(id);
    ref.read(homePlaybackRevisionsProvider.notifier).refresh([id.sourceId]);
  }

  void _showControls({bool autoHide = true}) {
    if (!mounted || _locked) return;
    _hideTimer?.cancel();
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    if (autoHide &&
        (_session?.clock.playing ?? false) &&
        !_dragging &&
        !_progressDragging) {
      _hideTimer = Timer(const Duration(milliseconds: 3600), () {
        if (mounted &&
            !_locked &&
            !_dragging &&
            !_progressDragging &&
            (_session?.clock.playing ?? false)) {
          setState(() => _controlsVisible = false);
        }
      });
    }
  }

  void _onSurfaceTap() {
    if (_locked) return;
    _hideTimer?.cancel();
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _showControls();
  }

  void _toggleLock() {
    _hideTimer?.cancel();
    setState(() {
      _locked = !_locked;
      _controlsVisible = !_locked;
    });
    if (!_locked) _showControls();
  }

  void _showHud(
    String text, {
    String? detail,
    double? progress,
    bool autoHide = true,
    bool hideControls = false,
  }) {
    if (!mounted) return;
    _hudTimer?.cancel();
    if (hideControls) _hideTimer?.cancel();
    setState(() {
      _hudText = text;
      _hudDetail = detail;
      _hudProgress = progress;
      if (hideControls) _controlsVisible = false;
    });
    if (autoHide) _clearHudSoon();
  }

  void _clearHudSoon() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 1150), () {
      if (mounted) {
        setState(() {
          _hudText = null;
          _hudDetail = null;
          _hudProgress = null;
        });
      }
    });
  }

  Duration _clampTarget(Duration target, Duration duration) {
    if (target < Duration.zero) return Duration.zero;
    if (duration > Duration.zero && target > duration) return duration;
    return target;
  }

  Future<void> _seekRelative(
    Duration delta, {
    required String label,
    bool hideControls = false,
  }) async {
    final session = _session;
    if (_locked || !_ready(session)) return;
    final target = _clampTarget(
      session!.clock.position + delta,
      session.clock.duration,
    );
    await session.seek(target);
    if (!mounted) return;
    _showHud(
      label,
      detail: _formatPlayerTime(target),
      hideControls: hideControls,
    );
    if (!hideControls) _showControls();
  }

  Future<void> _togglePlayPause() async {
    final session = _session;
    if (_locked || !_ready(session)) return;
    await session!.toggle();
    if (!mounted) return;
    _showControls(autoHide: session.clock.playing);
  }

  void _enterPip() {
    final session = _session;
    if (_locked || _closing || !_ready(session)) return;
    final navigator = Navigator.of(context);
    if (!navigator.canPop()) return;
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    setState(() {
      _handedOffToPip = true;
      _closedByPage = true;
    });
    ref
        .read(iosPipControllerProvider.notifier)
        .start(session: session!, backend: _backend, request: widget.request);
    navigator.pop();
  }

  Future<void> _openAudioPopover() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    await showIosAudioPopover(
      context: context,
      anchorKey: _audioAnchorKey,
      session: session,
    );
    if (!mounted) return;
    if (!_locked) _showControls();
  }

  Future<void> _openSubtitlesPopover() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    await showIosSubtitlesPopover(
      context: context,
      anchorKey: _subtitlesAnchorKey,
      session: session,
    );
    if (!mounted) return;
    if (!_locked) _showControls();
  }

  Future<void> _openSettingsPopover() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    final action = await showIosSettingsPopover(
      context: context,
      anchorKey: _settingsAnchorKey,
      session: session,
    );
    if (!mounted) return;
    if (action == IosSettingsPopoverAction.screenshot) {
      await _openScreenshotSheet();
      return;
    }
    if (!_locked) _showControls();
  }

  Future<void> _openScreenshotSheet() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    final message = await showIosScreenshotSheet(
      context: context,
      session: session,
    );
    if (!mounted) return;
    if (message != null) _showHud(message);
    if (!_locked) _showControls();
  }

  Future<void> _openChapters() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    final manage = await showIosChaptersPopover(
      context: context,
      anchorKey: _chaptersAnchorKey,
      session: session,
    );
    if (mounted && manage == true && _session != null) {
      _hideTimer?.cancel();
      await showIosMarkerSheet(context: context, session: _session!);
    }
    if (mounted && !_locked) _showControls();
  }

  Future<void> _openDisplayMode() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    await showIosDisplayModePopover(
      context: context,
      anchorKey: _displayModeAnchorKey,
      session: session,
    );
    if (mounted && !_locked) _showControls();
  }

  Future<void> _openSpeedPopover() async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    await showIosSpeedPopover(
      context: context,
      anchorKey: _speedAnchorKey,
      session: session,
    );
    if (!mounted) return;
    if (!_locked) setState(() {});
    if (!_locked) _showControls();
  }

  void _openEpisodeRail() {
    final session = _session;
    if (_locked || _closing || session == null) return;
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    setState(() {
      _episodeRailOpen = true;
      _controlsVisible = false;
    });
  }

  void _closeEpisodeRail({bool revealControls = true}) {
    if (!_episodeRailOpen) return;
    setState(() => _episodeRailOpen = false);
    if (revealControls && mounted && !_locked) _showControls();
  }

  Future<void> _selectDirectoryItem(IndexedMedia item) async {
    final session = _session;
    if (session == null || _closing) return;
    final same = session.item?.identity == item.identity;
    setState(() => _episodeRailOpen = false);
    if (!same) {
      final record = await ref
          .read(playbackRepositoryProvider)
          .read(item.identity);
      if (!mounted) return;
      await session.open(
        item.identity,
        at: record.watched ? Duration.zero : null,
      );
    }
    if (!mounted) return;
    if (!same && _session?.item?.identity == item.identity) {
      _showHud(
        iosDirectoryPrimaryLabel(item),
        detail: iosDirectorySecondaryLabel(item),
      );
    }
    _showControls();
  }

  void _onDoubleTap() {
    if (_locked) return;
    final width = MediaQuery.sizeOf(context).width;
    final offset = _doubleTapOffset;
    final left = (offset?.dx ?? width / 2) < width / 2;
    unawaited(
      _seekRelative(
        Duration(seconds: left ? -10 : 10),
        label: left ? '-10 秒' : '+10 秒',
        hideControls: true,
      ),
    );
  }

  void _onPanStart(DragStartDetails details) {
    final session = _session;
    if (_locked || !_ready(session)) return;
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    final size = MediaQuery.sizeOf(context);
    _dragStart = details.localPosition;
    _dragStartPosition = session!.clock.position;
    _dragStartVolume = session.clock.volume;
    _dragStartBrightness = _brightness;
    _dragWidth = size.width > 0 ? size.width : 1;
    _dragHeight = size.height > 0 ? size.height : 1;
    _dragLeft = details.localPosition.dx < _dragWidth / 2;
    _dragHorizontal = false;
    _dragVertical = false;
    _dragVolume = null;
    _seekPreview = null;
    setState(() => _dragging = true);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final start = _dragStart;
    final session = _session;
    if (start == null || _locked || !_ready(session)) return;
    final total = details.localPosition - start;
    if (!_dragHorizontal && !_dragVertical) {
      if (total.dx.abs() > 8 && total.dx.abs() > total.dy.abs() * 1.2) {
        _dragHorizontal = true;
      } else if (total.dy.abs() > 8 && total.dy.abs() > total.dx.abs() * 1.2) {
        _dragVertical = true;
      } else {
        return;
      }
    }
    if (_dragHorizontal) {
      final durationMs = session!.clock.duration.inMilliseconds;
      if (durationMs <= 0) return;
      final deltaMs = (total.dx / _dragWidth) * durationMs;
      final targetMs = (_dragStartPosition.inMilliseconds + deltaMs)
          .round()
          .clamp(0, durationMs);
      final target = Duration(milliseconds: targetMs);
      if (_seekPreview != target) {
        setState(() => _seekPreview = target);
      }
      final diff = target - _dragStartPosition;
      final sign = diff.isNegative ? '-' : '+';
      _showHud(
        '$sign${_formatPlayerTime(diff.abs())}',
        detail:
            '${_formatPlayerTime(target)} / ${_formatPlayerTime(session.clock.duration)}',
        progress: durationMs > 0 ? targetMs / durationMs : null,
        autoHide: false,
        hideControls: true,
      );
    } else if (_dragVertical) {
      final dy = start.dy - details.localPosition.dy;
      if (_dragLeft) {
        final next = (_dragStartBrightness + (dy / _dragHeight) * 1.6)
            .clamp(.15, 1.0)
            .toDouble();
        if ((_brightness - next).abs() > .001) {
          setState(() => _brightness = next);
        }
        _showHud(
          '亮度 ${(next * 100).round()}%',
          progress: (next - .15) / .85,
          autoHide: false,
          hideControls: true,
        );
      } else {
        final next = (_dragStartVolume + (dy / _dragHeight) * 120)
            .clamp(0.0, 100.0)
            .toDouble();
        _dragVolume = next;
        if ((session!.clock.volume - next).abs() >= .5 ||
            next == 0 ||
            next == 100) {
          unawaited(session.volume(next, remember: false));
        }
        _showHud('音量 ${next.round()}%', progress: next / 100, autoHide: false);
      }
    }
  }

  Future<void> _finishDrag({bool cancel = false}) async {
    if (!_dragging && _dragStart == null) return;
    final horizontal = _dragHorizontal;
    final target = _seekPreview;
    final vertical = _dragVertical;
    final dragLeft = _dragLeft;
    final volume = _dragVolume;
    final session = _session;
    _dragStart = null;
    _dragging = false;
    _dragHorizontal = false;
    _dragVertical = false;
    _seekPreview = null;
    _dragVolume = null;
    if (mounted) setState(() {});
    if (!cancel &&
        horizontal &&
        target != null &&
        _ready(session) &&
        !_locked) {
      await session!.seek(target);
      if (mounted) {
        _showHud(
          '跳转到 ${_formatPlayerTime(target)}',
          autoHide: true,
          hideControls: true,
        );
      }
      return;
    }
    if (!cancel &&
        vertical &&
        !dragLeft &&
        volume != null &&
        _ready(session) &&
        !_locked) {
      await session!.volume(volume, remember: true);
      if (mounted) _clearHudSoon();
      return;
    }
    if (mounted) _clearHudSoon();
  }

  void _updateProgressPreview(
    double dx,
    double width,
    PlaybackSession session,
  ) {
    final durationMs = session.clock.duration.inMilliseconds;
    if (durationMs <= 0 || width <= 0) return;
    final fraction = (dx / width).clamp(0.0, 1.0).toDouble();
    final target = Duration(milliseconds: (durationMs * fraction).round());
    if (_seekPreview != target) {
      setState(() => _seekPreview = target);
    }
  }

  Future<void> _commitProgressSeek(
    PlaybackSession session, {
    bool cancel = false,
  }) async {
    final target = _seekPreview;
    if (mounted) {
      setState(() {
        _progressDragging = false;
        _seekPreview = null;
      });
    }
    if (!cancel && target != null && !_locked) {
      await session.seek(target);
      if (mounted) _showHud('跳转到 ${_formatPlayerTime(target)}');
    }
    if (mounted) _showControls();
  }

  Future<void> _requestClose() async {
    if (_closing) return;
    setState(() => _closing = true);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    try {
      while (true) {
        final remaining = await _backend.close();
        if (remaining == null) {
          _closedByPage = true;
          break;
        }
        if (!mounted) {
          await _backend.close(discardProgress: true);
          _closedByPage = true;
          return;
        }
        final choice = await showIosPlayerSaveFailureDialog(context);
        if (choice == 'discard') {
          await _backend.close(discardProgress: true);
          _closedByPage = true;
          break;
        }
      }
      if (!mounted) return;
      _showFinalRefresh();
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _closing = false);
      _showHud('无法退出播放器，请重试');
    }
  }

  void _showFinalRefresh() {
    final session = _session;
    final identity = session?.item?.identity ?? widget.request.identity;
    ref.read(playbackCheckpointProvider.notifier).refresh(identity);
    ref.read(homePlaybackRevisionsProvider.notifier).refresh([
      identity.sourceId,
    ]);
  }

  String _displayTitle(PlaybackSession? session) {
    final title = widget.request.title.trim();
    if (title.isNotEmpty) return title;
    return session?.item?.title ?? '正在播放';
  }

  String? _displaySubtitle(PlaybackSession? session) {
    final item = session?.item;
    if (item == null) return widget.request.subtitle;
    if (item.type == 'episode') {
      final season = item.seasonNumber;
      final number = item.episodeNumber;
      final label = season != null && number != null
          ? '第$season季 · 第$number集'
          : item.episodeLabel;
      return '$label · ${item.title}';
    }
    if (item.title != widget.request.title) {
      final part = parseIosMoviePartTitle(item.title);
      if (part != null) return part.label;
      return widget.request.subtitle ?? item.title;
    }
    return widget.request.subtitle;
  }

  /// The next queue item only when this is an episode queue or an ordered
  /// multi-part movie; single movies keep `queue.items == [current]`.
  IndexedMedia? _nextItem(PlaybackSession? session) {
    final current = session?.item;
    if (session == null || current == null) return null;
    final items = session.queue.items;
    if (items.length < 2) return null;
    final next = items[1];
    return next.identity == current.identity ? null : next;
  }

  IndexedMedia? _previousItem(PlaybackSession? session) {
    final current = session?.item;
    if (session == null || current == null) return null;
    final sequence = session.queue.sequence;
    final index = sequence.indexWhere((i) => i.identity == current.identity);
    if (index <= 0) return null;
    final previous = sequence[index - 1];
    return previous.identity == current.identity ? null : previous;
  }

  String _previousActionLabel(
    PlaybackSession? session,
    IndexedMedia previous,
  ) => session?.item?.type == 'episode' || previous.type == 'episode'
      ? '上一集'
      : '上一部';

  String? _previousActionDetail(IndexedMedia previous) =>
      previous.type == 'episode'
      ? previous.episodeLabel
      : parseIosMoviePartTitle(previous.title)?.label;

  Future<void> _playPrevious() async {
    final session = _session;
    if (_locked || _closing || !_ready(session)) return;
    final previous = _previousItem(session);
    if (previous == null) return;
    final label = _previousActionLabel(session, previous);
    _hideTimer?.cancel();
    await session!.adjacent(-1);
    if (!mounted || !identical(_session, session)) return;
    if (_session?.item?.identity == previous.identity) {
      _showHud(label, detail: _previousActionDetail(previous));
    }
    _showControls();
  }

  String _nextActionLabel(PlaybackSession? session) =>
      session?.item?.type == 'episode' || _nextItem(session)?.type == 'episode'
      ? '下一集'
      : '下一部';

  String? _nextActionDetail(IndexedMedia next) => next.type == 'episode'
      ? next.episodeLabel
      : parseIosMoviePartTitle(next.title)?.label;

  Future<void> _playNext() async {
    final session = _session;
    if (_locked || _closing || !_ready(session)) return;
    final next = _nextItem(session);
    if (next == null) return;
    final label = _nextActionLabel(session);
    _hideTimer?.cancel();
    await session!.adjacent(1);
    if (!mounted || !identical(_session, session)) return;
    if (_session?.item?.identity == next.identity) {
      _showHud(label, detail: _nextActionDetail(next));
    }
    _showControls();
  }

  Widget _speedHudPill(bool visible, int? speedBytes) => AnimatedOpacity(
    key: const ValueKey('ios-player-speed-hud'),
    opacity: visible ? 1 : 0,
    duration: const Duration(milliseconds: 180),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xA6000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x33FFFFFF), width: .7),
      ),
      child: Text(
        formatIosPlayerNetworkSpeed(speedBytes),
        key: const ValueKey('ios-player-speed-text'),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final errorText = _starting ? _openError : (_openError ?? session?.error);
    final loading =
        errorText == null && (_starting || session == null || session.loading);
    final buffering =
        errorText == null &&
        !loading &&
        session != null &&
        session.clock.buffering;
    final controlsShown =
        !_locked &&
        !_episodeRailOpen &&
        errorText == null &&
        (_controlsVisible ||
            session == null ||
            !session.clock.playing ||
            loading);
    final directoryItems = session == null
        ? const <IndexedMedia>[]
        : iosEpisodeDirectoryItems(session);
    final title = _displayTitle(session);
    final subtitle = _displaySubtitle(session);
    final nextItem = _nextItem(session);
    final previousItem = _previousItem(session);
    final viewPadding = MediaQuery.paddingOf(context);
    final landscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final remoteMedia =
        session?.item?.remote != null ||
        (session?.httpStream ?? false) ||
        (session?.item == null && widget.request.remoteMedia);
    final localFile = session?.filePath != null;
    final showNetworkSpeed = shouldShowIosNetworkSpeed(
      remoteMedia: remoteMedia,
      localFile: localFile,
      loading: _starting || (session?.loading ?? false),
      hasError: errorText != null,
      controlsLocked: _locked,
      controlsVisible: controlsShown,
      playing: session?.clock.playing ?? false,
    );
    final notice = errorText != null ? null : _playbackNotice(session);

    Widget glassButton({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      double size = 42,
      double iconSize = 20,
    }) => Semantics(
      button: true,
      label: label,
      child: CupertinoButton(
        key: key,
        padding: EdgeInsets.zero,
        minimumSize: Size.square(size),
        onPressed: onPressed,
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: const Color(0x66131518),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x3DFFFFFF), width: .8),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: iconSize, color: Colors.white),
            ),
          ),
        ),
      ),
    );

    Widget topBar() => Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          12 + viewPadding.left,
          viewPadding.top + (landscape ? 4 : 6),
          12 + viewPadding.right,
          14,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xCC000000), Color(0x66000000), Color(0x00000000)],
            stops: [0, .58, 1],
          ),
        ),
        child: Row(
          children: [
            glassButton(
              key: const ValueKey('ios-player-back'),
              icon: CupertinoIcons.xmark,
              label: '关闭播放器',
              onPressed: _closing ? null : () => unawaited(_requestClose()),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    key: const ValueKey('ios-player-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.2,
                      shadows: [
                        Shadow(
                          color: Color(0x66000000),
                          blurRadius: 8,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      key: const ValueKey('ios-player-subtitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .74),
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        shadows: const [
                          Shadow(
                            color: Color(0x59000000),
                            blurRadius: 6,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              key: _chaptersAnchorKey,
              child: glassButton(
                key: const ValueKey('ios-player-chapters'),
                icon: CupertinoIcons.book,
                label: '章节',
                onPressed: session == null
                    ? null
                    : () => unawaited(_openChapters()),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              key: _displayModeAnchorKey,
              child: glassButton(
                key: const ValueKey('ios-player-display'),
                icon: CupertinoIcons.rectangle_arrow_up_right_arrow_down_left,
                label: '画面比例与显示模式',
                onPressed: session == null
                    ? null
                    : () => unawaited(_openDisplayMode()),
              ),
            ),
            const SizedBox(width: 8),
            glassButton(
              key: const ValueKey('ios-player-pip'),
              icon: CupertinoIcons.rectangle_on_rectangle,
              label: '画中画',
              onPressed: _enterPip,
            ),
          ],
        ),
      ),
    );

    Widget centerControls() {
      final playing = session?.clock.playing ?? false;
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keep the play button at the exact screen center when only one
            // of the optional previous/next episode buttons is present.
            if (nextItem != null && previousItem == null)
              const SizedBox(width: 52),
            if (previousItem != null) ...[
              glassButton(
                key: const ValueKey('ios-player-previous'),
                icon: CupertinoIcons.backward_end,
                label: _previousActionLabel(session, previousItem),
                size: 42,
                onPressed: _closing || !_ready(session)
                    ? null
                    : () => unawaited(_playPrevious()),
              ),
              const SizedBox(width: 10),
            ],
            glassButton(
              key: const ValueKey('ios-player-back10'),
              icon: CupertinoIcons.gobackward_10,
              label: '快退 10 秒',
              size: 50,
              iconSize: 25,
              onPressed: _locked
                  ? null
                  : () => unawaited(
                      _seekRelative(
                        const Duration(seconds: -10),
                        label: '-10 秒',
                      ),
                    ),
            ),
            SizedBox(width: landscape ? 30 : 26),
            Semantics(
              button: true,
              label: playing ? '暂停' : '播放',
              child: CupertinoButton(
                key: const ValueKey('ios-player-play-pause'),
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(72),
                onPressed: _closing ? null : _togglePlayPause,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF7F5EF),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x59000000),
                        blurRadius: 22,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: .82,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Icon(
                      playing
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      key: ValueKey(playing),
                      size: 34,
                      color: const Color(0xFF141416),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: landscape ? 30 : 26),
            glassButton(
              key: const ValueKey('ios-player-forward10'),
              icon: CupertinoIcons.goforward_10,
              label: '快进 10 秒',
              size: 50,
              iconSize: 25,
              onPressed: _locked
                  ? null
                  : () => unawaited(
                      _seekRelative(
                        const Duration(seconds: 10),
                        label: '+10 秒',
                      ),
                    ),
            ),
            if (nextItem != null) ...[
              const SizedBox(width: 10),
              glassButton(
                key: const ValueKey('ios-player-next'),
                icon: CupertinoIcons.forward_end,
                label: _nextActionLabel(session),
                size: 42,
                onPressed: _closing || !_ready(session)
                    ? null
                    : () => unawaited(_playNext()),
              ),
            ],
            if (previousItem != null && nextItem == null)
              const SizedBox(width: 52),
          ],
        ),
      );
    }

    Widget progressBar(PlaybackSession session) {
      final duration = session.clock.duration;
      final position = _seekPreview ?? session.clock.position;
      final durationMs = duration.inMilliseconds;
      final fraction = durationMs > 0
          ? (position.inMilliseconds / durationMs).clamp(0.0, 1.0).toDouble()
          : 0.0;
      final increasedMs = (position + const Duration(seconds: 10))
          .inMilliseconds
          .clamp(0, durationMs > 0 ? durationMs : 1 << 53);
      final decreasedMs = (position - const Duration(seconds: 10))
          .inMilliseconds
          .clamp(0, durationMs > 0 ? durationMs : position.inMilliseconds);
      final increased = Duration(milliseconds: increasedMs);
      final decreased = Duration(milliseconds: decreasedMs);
      return Semantics(
        slider: true,
        label: '播放进度',
        value:
            '${_formatPlayerTime(position)} / ${_formatPlayerTime(duration)}',
        increasedValue:
            '${_formatPlayerTime(increased)} / ${_formatPlayerTime(duration)}',
        decreasedValue:
            '${_formatPlayerTime(decreased)} / ${_formatPlayerTime(duration)}',
        onIncrease: _locked || !_ready(session)
            ? null
            : () => unawaited(
                _seekRelative(const Duration(seconds: 10), label: '+10 秒'),
              ),
        onDecrease: _locked || !_ready(session)
            ? null
            : () => unawaited(
                _seekRelative(const Duration(seconds: -10), label: '-10 秒'),
              ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              key: const ValueKey('ios-player-progress'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                if (_locked || !_ready(session)) return;
                _hideTimer?.cancel();
                _updateProgressPreview(
                  details.localPosition.dx,
                  width,
                  session,
                );
                unawaited(_commitProgressSeek(session));
              },
              onHorizontalDragStart: (details) {
                if (_locked || !_ready(session)) return;
                _hideTimer?.cancel();
                _progressDragging = true;
                _updateProgressPreview(
                  details.localPosition.dx,
                  width,
                  session,
                );
              },
              onHorizontalDragUpdate: (details) {
                if (_locked || !_ready(session)) return;
                _updateProgressPreview(
                  details.localPosition.dx,
                  width,
                  session,
                );
              },
              onHorizontalDragEnd: (_) {
                if (!_progressDragging) return;
                unawaited(_commitProgressSeek(session));
              },
              onHorizontalDragCancel: () {
                if (!_progressDragging) return;
                unawaited(_commitProgressSeek(session, cancel: true));
              },
              child: SizedBox(
                height: 32,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .24),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: fraction,
                      child: Container(
                        key: const ValueKey('ios-player-progress-fill'),
                        height: 4,
                        decoration: BoxDecoration(
                          color: iosPlayerAccent,
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66E3A84B), blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                    if (durationMs > 0)
                      Align(
                        alignment: Alignment(-1 + fraction * 2, 0),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: _progressDragging || _seekPreview != null
                              ? 18
                              : 13,
                          height: _progressDragging || _seekPreview != null
                              ? 18
                              : 13,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x80000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    Widget bottomBar(PlaybackSession? session) => Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          16 + viewPadding.left,
          landscape ? 18 : 32,
          16 + viewPadding.right,
          viewPadding.bottom + (landscape ? 8 : 12),
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0x80000000), Color(0xD9000000)],
            stops: [0, .52, 1],
          ),
        ),
        child: session == null
            ? const SizedBox(height: 44)
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        progressBar(session),
                        const SizedBox(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Row(
                            children: [
                              Text(
                                _formatPlayerTime(
                                  _seekPreview ?? session.clock.position,
                                ),
                                key: const ValueKey('ios-player-position'),
                                style: TextStyle(
                                  color: _seekPreview == null
                                      ? Colors.white
                                      : iosPlayerAccent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              Text(
                                session.options.showRemainingTime
                                    ? '-${_formatPlayerTime(session.clock.duration > (_seekPreview ?? session.clock.position) ? session.clock.duration - (_seekPreview ?? session.clock.position) : Duration.zero)}'
                                    : _formatPlayerTime(session.clock.duration),
                                key: const ValueKey('ios-player-duration'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: .62),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: landscape ? 8 : 12),
                        Row(
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (directoryItems.length > 1) ...[
                                  _IosPlayerDirectoryButton(
                                    active: _episodeRailOpen,
                                    onTap: _episodeRailOpen
                                        ? () => _closeEpisodeRail()
                                        : _openEpisodeRail,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                SizedBox(
                                  key: _speedAnchorKey,
                                  child: _IosPlayerSpeedButton(
                                    rate: session.clock.rate,
                                    onTap: () => unawaited(_openSpeedPopover()),
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  key: _subtitlesAnchorKey,
                                  child: _IosPlayerRightIconButton(
                                    key: const ValueKey('ios-player-subtitles'),
                                    icon: CupertinoIcons.chat_bubble_text,
                                    label: '字幕',
                                    onTap: () =>
                                        unawaited(_openSubtitlesPopover()),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  key: _audioAnchorKey,
                                  child: _IosPlayerRightIconButton(
                                    key: const ValueKey('ios-player-audio'),
                                    icon: CupertinoIcons.waveform,
                                    label: '音频',
                                    onTap: () => unawaited(_openAudioPopover()),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  key: _settingsAnchorKey,
                                  child: _IosPlayerRightIconButton(
                                    key: const ValueKey('ios-player-settings'),
                                    icon: CupertinoIcons.gear_alt,
                                    label: '更多设置',
                                    onTap: () =>
                                        unawaited(_openSettingsPopover()),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );

    Widget hud() => IgnorePointer(
      child: Center(
        child: Container(
          key: const ValueKey('ios-player-hud'),
          constraints: const BoxConstraints(minWidth: 132),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          decoration: BoxDecoration(
            color: const Color(0xD916171A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x38FFFFFF), width: .8),
            boxShadow: const [
              BoxShadow(
                color: Color(0x59000000),
                blurRadius: 22,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _hudText ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (_hudDetail != null) ...[
                const SizedBox(height: 4),
                Text(
                  _hudDetail!,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .78),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (_hudProgress != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: 112,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 4,
                      child: ColoredBox(
                        color: Colors.white.withValues(alpha: .22),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: _hudProgress!.clamp(0.0, 1.0),
                            child: const ColoredBox(color: iosPlayerAccent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    Widget noticeOverlay(String message) => Positioned(
      top: viewPadding.top + 90,
      left: 16 + viewPadding.left,
      right: 16 + viewPadding.right,
      child: IgnorePointer(
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: Container(
              key: const ValueKey('ios-player-notice'),
              constraints: const BoxConstraints(maxWidth: 360),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xE61F1C19),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0x66F2B24C), width: .7),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    CupertinoIcons.exclamationmark_triangle,
                    size: 15,
                    color: Color(0xFFF2B24C),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      message,
                      key: const ValueKey('ios-player-notice-text'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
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

    Widget loadingOverlay() => IgnorePointer(
      child: Center(
        child: Container(
          key: const ValueKey('ios-player-loading'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoActivityIndicator(radius: 14, color: Colors.white),
              SizedBox(height: 12),
              Text(
                '正在准备播放…',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget bufferingOverlay() => Positioned(
      top: viewPadding.top + (notice != null ? 136 : 92),
      left: 16 + viewPadding.left,
      right: 16 + viewPadding.right,
      child: IgnorePointer(
        child: Center(
          child: Container(
            key: const ValueKey('ios-player-buffering'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x33FFFFFF), width: .7),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoActivityIndicator(radius: 7, color: Colors.white),
                SizedBox(width: 8),
                Text(
                  '正在缓冲…',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Widget errorOverlay(String message) => Center(
      child: Container(
        key: const ValueKey('ios-player-error'),
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: const Color(0xE61A1A1A),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x33FFFFFF), width: .7),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              CupertinoIcons.exclamationmark_triangle,
              color: Color(0xFFF2B24C),
              size: 30,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CupertinoButton(
                  key: const ValueKey('ios-player-error-close'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  onPressed: _closing ? null : () => unawaited(_requestClose()),
                  child: const Text(
                    '退出',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 10),
                CupertinoButton.filled(
                  key: const ValueKey('ios-player-retry'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  onPressed: _closing || _starting
                      ? null
                      : () => unawaited(_startPlayback()),
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_episodeRailOpen) {
            _closeEpisodeRail();
            return;
          }
          unawaited(_requestClose());
        },
        child: CupertinoPageScaffold(
          key: const ValueKey('ios-player-page'),
          backgroundColor: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              if (session?.engine != null && !_handedOffToPip)
                Positioned.fill(
                  child: KeyedSubtree(
                    key: const ValueKey('ios-player-surface'),
                    child: session!.engine!.surface(),
                  ),
                ),
              if (_brightness < .999)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      key: const ValueKey('ios-player-brightness'),
                      color: Colors.black.withValues(
                        alpha: ((1 - _brightness) * .92).clamp(0.0, .92),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('ios-player-gesture-area'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _locked ? null : _onSurfaceTap,
                  onDoubleTapDown: _locked
                      ? null
                      : (details) => _doubleTapOffset = details.localPosition,
                  onDoubleTap: _locked ? null : _onDoubleTap,
                  onPanStart: _locked ? null : _onPanStart,
                  onPanUpdate: _locked ? null : _onPanUpdate,
                  onPanEnd: _locked ? null : (_) => unawaited(_finishDrag()),
                  onPanCancel: _locked
                      ? null
                      : () => unawaited(_finishDrag(cancel: true)),
                  child: const SizedBox.expand(),
                ),
              ),
              if (loading) loadingOverlay(),
              if (buffering) bufferingOverlay(),
              if (errorText != null) errorOverlay(errorText),
              if (notice != null) noticeOverlay(notice),
              if (!_locked &&
                  !_episodeRailOpen &&
                  errorText == null &&
                  session != null)
                Positioned(
                  left: 16 + viewPadding.left,
                  right: 16 + viewPadding.right,
                  bottom:
                      viewPadding.bottom +
                      (controlsShown ? (landscape ? 126 : 148) : 34),
                  child: Center(
                    child: IosPlayerMarkerSkipPrompt(session: session),
                  ),
                ),
              if (!_locked)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !controlsShown,
                    child: AnimatedOpacity(
                      key: const ValueKey('ios-player-controls'),
                      opacity: controlsShown ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          topBar(),
                          centerControls(),
                          bottomBar(session),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Transform.translate(
                              offset: Offset(0, previousItem != null ? -74 : 0),
                              child: Padding(
                                padding: EdgeInsets.only(
                                  left: viewPadding.left + 12,
                                ),
                                child: glassButton(
                                  key: const ValueKey('ios-player-lock'),
                                  icon: CupertinoIcons.lock_open,
                                  label: '锁定控制栏',
                                  onPressed: _toggleLock,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_episodeRailOpen &&
                  !_locked &&
                  errorText == null &&
                  session != null &&
                  directoryItems.length > 1)
                Positioned.fill(
                  child: Stack(
                    children: [
                      GestureDetector(
                        key: const ValueKey('ios-player-episode-rail-backdrop'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _closeEpisodeRail,
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: IosPlayerEpisodeRail(
                          items: directoryItems,
                          currentIdentity: session.item?.identity,
                          onSelect: (item) =>
                              unawaited(_selectDirectoryItem(item)),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_locked)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(left: viewPadding.left + 12),
                    child: glassButton(
                      key: const ValueKey('ios-player-unlock'),
                      icon: CupertinoIcons.lock,
                      label: '解锁控制栏',
                      size: 42,
                      iconSize: 19,
                      onPressed: _toggleLock,
                    ),
                  ),
                ),
              if (session != null || widget.request.remoteMedia)
                Positioned(
                  top: viewPadding.top + 54,
                  right: viewPadding.right + 14,
                  child: IgnorePointer(
                    child: session != null
                        ? ValueListenableBuilder<VideoClock>(
                            valueListenable: session.timeline,
                            builder: (context, clock, _) {
                              final speedBytes =
                                  errorText != null ||
                                      _starting ||
                                      session.loading
                                  ? null
                                  : clock.networkBytesPerSecond;
                              return _speedHudPill(
                                showNetworkSpeed,
                                speedBytes,
                              );
                            },
                          )
                        : _speedHudPill(showNetworkSpeed, null),
                  ),
                ),
              if (_hudText != null) hud(),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosPlayerRightIconButton extends StatelessWidget {
  const _IosPlayerRightIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(48),
      onPressed: onTap,
      child: Icon(icon, size: 24, color: Colors.white.withValues(alpha: .94)),
    ),
  );
}

class _IosPlayerSpeedButton extends StatelessWidget {
  const _IosPlayerSpeedButton({required this.rate, required this.onTap});

  final double rate;
  final VoidCallback onTap;

  static String formatCompactRate(double rate) {
    final formatted = formatIosPlaybackRate(rate);
    return formatted.endsWith('.0x')
        ? '${formatted.substring(0, formatted.length - 3)}x'
        : formatted;
  }

  @override
  Widget build(BuildContext context) {
    final label = formatCompactRate(rate);
    final active = (rate - 1).abs() > .001;
    return Semantics(
      button: true,
      label: '播放倍速 $label',
      child: CupertinoButton(
        key: const ValueKey('ios-player-speed'),
        padding: EdgeInsets.zero,
        minimumSize: const Size(52, 48),
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            label,
            style: TextStyle(
              color: active ? iosPlayerAccent : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _IosPlayerDirectoryButton extends StatelessWidget {
  const _IosPlayerDirectoryButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '分集目录',
    selected: active,
    child: CupertinoButton(
      key: const ValueKey('ios-player-episodes'),
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(48),
      onPressed: onTap,
      child: Icon(
        CupertinoIcons.list_bullet,
        size: 26,
        color: active ? iosPlayerAccent : Colors.white,
      ),
    ),
  );
}
