import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Colors, LinearGradient;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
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
import 'ios_player_panels.dart';
import 'ios_player_save_dialog.dart';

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
  int _closeRequestsSeen = 0;
  int _lastRenderedSecond = -1;

  @override
  void initState() {
    super.initState();
    ref.read(iosPipControllerProvider.notifier).clear();
    _backend = widget.backend ?? ref.read(iosPlaybackBackendProvider);
    _checkpointSub = _backend.checkpointChanges.listen(_onCheckpoint);
    _backend.sessionListenable.addListener(_onBackendSessionChanged);
    _onBackendSessionChanged();
    unawaited(_startPlayback());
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
    super.dispose();
  }

  bool _ready(PlaybackSession? session) =>
      session != null &&
      session.engine != null &&
      !session.loading &&
      session.error == null;

  Future<void> _startPlayback() async {
    if (!mounted) return;
    setState(() {
      _starting = true;
      _openError = null;
    });
    try {
      await _backend.open(
        widget.request.identity,
        waitForSurface: _waitForSurface,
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
      _lastRenderedSecond = -1;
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
    if (playing != _wasPlaying || loading != _wasLoading) {
      _onSessionChanged();
      return;
    }
    final second = session.clock.position.inSeconds;
    if (second != _lastRenderedSecond) {
      _lastRenderedSecond = second;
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

  Future<void> _openPanel(IosPlayerPanelKind kind) async {
    final session = _session;
    if (_locked || session == null) return;
    _hideTimer?.cancel();
    _showControls(autoHide: false);
    await showIosPlayerPanel(context, kind: kind, session: session);
    if (mounted && !_locked) _showControls();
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

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final errorText = _openError ?? session?.error;
    final loading =
        errorText == null && (_starting || session == null || session.loading);
    final controlsShown =
        !_locked &&
        errorText == null &&
        (_controlsVisible ||
            session == null ||
            !session.clock.playing ||
            loading);
    final title = _displayTitle(session);
    final subtitle = _displaySubtitle(session);
    final nextItem = _nextItem(session);
    final remoteMedia =
        session?.item?.remote != null || (session?.httpStream ?? false);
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

    Widget glassButton({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      double size = 40,
      double iconSize = 20,
    }) => Semantics(
      button: true,
      label: label,
      child: CupertinoButton(
        key: key,
        padding: EdgeInsets.zero,
        minimumSize: Size.square(size),
        onPressed: onPressed,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: const Color(0x66000000),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x40FFFFFF), width: .7),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: iconSize, color: Colors.white),
        ),
      ),
    );

    Widget topBar() => Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.paddingOf(context).top + 6,
          12,
          12,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xB3000000), Color(0x00000000)],
          ),
        ),
        child: Row(
          children: [
            glassButton(
              key: const ValueKey('ios-player-back'),
              icon: CupertinoIcons.chevron_back,
              label: '返回',
              onPressed: _closing ? null : () => unawaited(_requestClose()),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    key: const ValueKey('ios-player-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      key: const ValueKey('ios-player-subtitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .78),
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (nextItem != null) ...[
              glassButton(
                key: const ValueKey('ios-player-next'),
                icon: CupertinoIcons.forward_end,
                label: _nextActionLabel(session),
                onPressed: _closing || !_ready(session)
                    ? null
                    : () => unawaited(_playNext()),
              ),
              const SizedBox(width: 8),
            ],
            glassButton(
              key: const ValueKey('ios-player-lock'),
              icon: CupertinoIcons.lock_open,
              label: '锁定控制栏',
              onPressed: _toggleLock,
            ),
          ],
        ),
      ),
    );

    Widget centerControls() => Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          glassButton(
            key: const ValueKey('ios-player-back10'),
            icon: CupertinoIcons.gobackward_10,
            label: '快退 10 秒',
            size: 48,
            iconSize: 26,
            onPressed: _locked
                ? null
                : () => unawaited(
                    _seekRelative(const Duration(seconds: -10), label: '-10 秒'),
                  ),
          ),
          const SizedBox(width: 26),
          Semantics(
            button: true,
            label: (session?.clock.playing ?? false) ? '暂停' : '播放',
            child: CupertinoButton(
              key: const ValueKey('ios-player-play-pause'),
              padding: EdgeInsets.zero,
              minimumSize: const Size.square(68),
              onPressed: _closing ? null : _togglePlayPause,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: const Color(0x73000000),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x52FFFFFF), width: .8),
                ),
                alignment: Alignment.center,
                child: Icon(
                  (session?.clock.playing ?? false)
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  size: 36,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(width: 26),
          glassButton(
            key: const ValueKey('ios-player-forward10'),
            icon: CupertinoIcons.goforward_10,
            label: '快进 10 秒',
            size: 48,
            iconSize: 26,
            onPressed: _locked
                ? null
                : () => unawaited(
                    _seekRelative(const Duration(seconds: 10), label: '+10 秒'),
                  ),
          ),
        ],
      ),
    );

    Widget progressBar(PlaybackSession session) {
      final duration = session.clock.duration;
      final position = _seekPreview ?? session.clock.position;
      final durationMs = duration.inMilliseconds;
      final fraction = durationMs > 0
          ? (position.inMilliseconds / durationMs).clamp(0.0, 1.0).toDouble()
          : 0.0;
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            key: const ValueKey('ios-player-progress'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (_locked || !_ready(session)) return;
              _hideTimer?.cancel();
              _updateProgressPreview(details.localPosition.dx, width, session);
              unawaited(_commitProgressSeek(session));
            },
            onHorizontalDragStart: (details) {
              if (_locked || !_ready(session)) return;
              _hideTimer?.cancel();
              _progressDragging = true;
              _updateProgressPreview(details.localPosition.dx, width, session);
            },
            onHorizontalDragUpdate: (details) {
              if (_locked || !_ready(session)) return;
              _updateProgressPreview(details.localPosition.dx, width, session);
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
              height: 30,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .28),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: fraction,
                    child: Container(
                      key: const ValueKey('ios-player-progress-fill'),
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .95),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  if (durationMs > 0)
                    Align(
                      alignment: Alignment(-1 + fraction * 2, 0),
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x55000000),
                              blurRadius: 6,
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
      );
    }

    Widget bottomBar(PlaybackSession? session) => Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          26,
          16,
          MediaQuery.paddingOf(context).bottom + 10,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xCC000000)],
          ),
        ),
        child: session == null
            ? const SizedBox(height: 44)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  progressBar(session),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        _formatPlayerTime(
                          _seekPreview ?? session.clock.position,
                        ),
                        key: const ValueKey('ios-player-position'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _formatPlayerTime(session.clock.duration),
                        key: const ValueKey('ios-player-duration'),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .78),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _IosPlayerPanelButton(
                          key: const ValueKey('ios-player-audio'),
                          icon: CupertinoIcons.music_note,
                          label: '音轨',
                          onTap: () =>
                              unawaited(_openPanel(IosPlayerPanelKind.audio)),
                        ),
                        const SizedBox(width: 8),
                        _IosPlayerPanelButton(
                          key: const ValueKey('ios-player-subtitles'),
                          icon: CupertinoIcons.captions_bubble,
                          label: '字幕',
                          onTap: () => unawaited(
                            _openPanel(IosPlayerPanelKind.subtitles),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _IosPlayerPanelButton(
                          key: const ValueKey('ios-player-speed'),
                          icon: CupertinoIcons.speedometer,
                          label: '倍速',
                          onTap: () =>
                              unawaited(_openPanel(IosPlayerPanelKind.speed)),
                        ),
                        if (session.qualityOptions.length > 1) ...[
                          const SizedBox(width: 8),
                          _IosPlayerPanelButton(
                            key: const ValueKey('ios-player-quality'),
                            icon: CupertinoIcons.tv,
                            label: '清晰度',
                            onTap: () => unawaited(
                              _openPanel(IosPlayerPanelKind.quality),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        _IosPlayerPanelButton(
                          key: const ValueKey('ios-player-stats'),
                          icon: CupertinoIcons.chart_bar,
                          label: '统计',
                          onTap: () =>
                              unawaited(_openPanel(IosPlayerPanelKind.stats)),
                        ),
                        if (!_locked) ...[
                          const SizedBox(width: 8),
                          _IosPlayerPanelButton(
                            key: const ValueKey('ios-player-pip'),
                            icon: CupertinoIcons.rectangle_on_rectangle,
                            label: '画中画',
                            onTap: _enterPip,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );

    Widget hud() => IgnorePointer(
      child: Center(
        child: Container(
          key: const ValueKey('ios-player-hud'),
          constraints: const BoxConstraints(minWidth: 130),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xCC141414),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x33FFFFFF), width: .7),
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
                  fontWeight: FontWeight.w600,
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
                        color: Colors.white.withValues(alpha: .25),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: _hudProgress!.clamp(0.0, 1.0),
                            child: const ColoredBox(color: Colors.white),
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
                  onPressed: _closing ? null : _startPlayback,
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
          if (!didPop) unawaited(_requestClose());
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
              if (errorText != null) errorOverlay(errorText),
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
                        ],
                      ),
                    ),
                  ),
                ),
              if (_locked)
                Positioned(
                  left: 16,
                  top: MediaQuery.paddingOf(context).top + 12,
                  child: glassButton(
                    key: const ValueKey('ios-player-unlock'),
                    icon: CupertinoIcons.lock,
                    label: '解锁控制栏',
                    size: 40,
                    iconSize: 19,
                    onPressed: _toggleLock,
                  ),
                ),
              if (session != null)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 54,
                  right: 14,
                  child: IgnorePointer(
                    child: ValueListenableBuilder<VideoClock>(
                      valueListenable: session.timeline,
                      builder: (context, clock, _) {
                        final speedBytes =
                            errorText != null || _starting || session.loading
                            ? null
                            : clock.networkBytesPerSecond;
                        return AnimatedOpacity(
                          key: const ValueKey('ios-player-speed-hud'),
                          opacity: showNetworkSpeed ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xA6000000),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0x33FFFFFF),
                                width: .7,
                              ),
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
                      },
                    ),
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

class _IosPlayerPanelButton extends StatelessWidget {
  const _IosPlayerPanelButton({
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
      minimumSize: const Size(0, 32),
      onPressed: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: const Color(0x4D000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x33FFFFFF), width: .7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
