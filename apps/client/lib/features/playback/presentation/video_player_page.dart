import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../../domain/media_source.dart';
import '../../../platform/player_window_gateway.dart'
    show hasNativePlayerWindowButtons;
import '../../../player/video_engine.dart';
import '../application/playback_session.dart';
import '../application/playback_timeline_controller.dart';
import '../domain/video_keyboard_shortcuts.dart';
import '../domain/transient_playback_target.dart';
import 'player_behavior_settings.dart';
import 'player_precision_controls.dart';
import 'player_playback_info.dart';
import 'player_shortcut_router.dart';
import 'player_surface_gestures.dart';
import 'player_timeline_scrubber.dart';
import 'player_track_popovers.dart';
import 'player_visuals.dart';
import 'player_window_coordinator.dart';

String formatPlayerNetworkSpeed(int? bytesPerSecond) {
  if (bytesPerSecond == null) return '-- KB/s';
  final bytes = bytesPerSecond < 0 ? 0 : bytesPerSecond;
  if (bytes == 0) return '0 KB/s';
  const bytesPerKilobyte = 1024;
  const bytesPerMegabyte = 1024 * 1024;
  if (bytes < 10 * bytesPerKilobyte) {
    return '${(bytes / bytesPerKilobyte).toStringAsFixed(1)} KB/s';
  }
  if (bytes < bytesPerMegabyte) {
    return '${(bytes / bytesPerKilobyte).floor()} KB/s';
  }
  return '${(bytes / bytesPerMegabyte).toStringAsFixed(1)} MB/s';
}

bool shouldShowPlayerControlLayer({
  required bool miniMode,
  required bool loading,
  required bool hasError,
  required bool controlsLocked,
  required bool controlsVisible,
  required bool playing,
}) =>
    !miniMode &&
    !controlsLocked &&
    (controlsVisible || !playing || loading || hasError);

bool shouldShowPlayerNetworkSpeed({
  required bool miniMode,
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
    shouldShowPlayerControlLayer(
      miniMode: miniMode,
      loading: loading,
      hasError: hasError,
      controlsLocked: controlsLocked,
      controlsVisible: controlsVisible,
      playing: playing,
    );

/// Desktop video canvas and primary controls.
///
/// The transport keeps the original command layout and panel behavior, while
/// the presentation uses a responsive dark dock so the controls stay legible
/// over video instead of inheriting the poster's light/dark surface palette.
class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    required this.identity,
    required this.session,
    required this.closeWindow,
    required this.setFullscreen,
    this.windowCoordinator,
    this.initialTransient,
    this.initialVersion,
    this.openExternal,
    super.key,
  });
  final MediaIdentity identity;
  final PlaybackSession session;
  final Future<void> Function() closeWindow;
  final Future<void> Function(bool) setFullscreen;
  final PlayerWindowCoordinator? windowCoordinator;
  final TransientPlaybackTarget? initialTransient;
  final String? initialVersion;
  final Future<void> Function()? openExternal;
  @override
  State<VideoPlayerPage> createState() => VideoPlayerPageState();
}

class VideoPlayerPageState extends State<VideoPlayerPage> {
  bool _fullscreen = false;
  bool _controls = true;
  bool _deferInitialDock = false;
  final _controlTick = ValueNotifier<int>(0);
  bool? _lastPlaying;

  // Keep the real clock running for checkpoints, markers and statistics.
  // Don't schedule a controls frame for position-only changes while hidden.
  void _onControlClock() {
    final clock = session.timeline.value;
    final changed = _lastPlaying != clock.playing;
    _lastPlaying = clock.playing;
    // A newly opened window may receive no pointer events at all.
    if (changed &&
        clock.playing &&
        _controls &&
        !(_hideTimer?.isActive ?? false)) {
      _show();
    }
    final visible = _miniMode
        ? _controls || !clock.playing
        : _controlsLayerVisible(clock);
    if (visible || changed) _controlTick.value++;
  }

  Future<void>? _closeRequest;
  bool get closing => _closeRequest != null;
  bool _hoverControls = false;
  double? _scrub;
  Timer? _hideTimer;
  Timer? _noticeTimer;
  Timer? _feedbackTimer;
  String? _notice;
  PlayerInlineNoticeKind _noticeKind = PlayerInlineNoticeKind.information;
  double? _volumeHud;
  bool _rateHud = false;
  bool get _wideFullscreen =>
      _fullscreen &&
      !_miniMode &&
      MediaQuery.sizeOf(context).width >= 860 &&
      MediaQuery.sizeOf(context).height >= 480;
  double get _buttonSize => _wideFullscreen ? 38 : 32;
  double get _playSize => _wideFullscreen ? 52 : 44;
  double get _transportGap => _wideFullscreen ? 14 : 10;
  bool _popoverActive = false;
  bool _controlsLocked = false;
  bool _showingPlaybackInfo = false;
  PlayerPanel? _activePanel;
  bool _maximized = false;
  Offset? _pointerActivityAnchor;
  final PlayerPalette _palette = const PlayerPalette(lightContent: true);
  final _dockAnchor = GlobalKey();
  final _episodeFocus = FocusNode(debugLabel: 'Player episodes');
  PlaybackSession get session => widget.session;
  bool get _miniMode => widget.windowCoordinator?.miniMode ?? false;
  @override
  void initState() {
    super.initState();
    // Keep the first macOS window frame free of the cold transport layout.
    // Do not defer opening the media, keyboard handling or window controls.
    if (defaultTargetPlatform == TargetPlatform.macOS &&
        widget.windowCoordinator != null &&
        session.engine == null &&
        session.error == null) {
      _deferInitialDock = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _deferInitialDock = false);
      });
    }
    _bindSession();
    unawaited(
      widget.initialTransient == null
          ? widget.initialVersion == null
                ? session.open(widget.identity)
                : session.openResource(widget.identity, widget.initialVersion)
          : session.openTransient(widget.initialTransient!),
    );
  }

  void _bindSession() {
    _lastPlaying = session.timeline.value.playing;
    session.timeline.addListener(_onControlClock);
    session.waitForSurface = _waitForSurface;
    session.closeRequests.addListener(_onEndClose);
  }

  void _unbindSession(PlaybackSession previous) {
    previous.timeline.removeListener(_onControlClock);
    previous.closeRequests.removeListener(_onEndClose);
    if (previous.waitForSurface == _waitForSurface) {
      previous.waitForSurface = null;
    }
  }

  @override
  void didUpdateWidget(VideoPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != session) {
      _unbindSession(oldWidget.session);
      _bindSession();
    }
  }

  @override
  void dispose() {
    _unbindSession(session);
    _controlTick.dispose();
    _episodeFocus.dispose();
    _hideTimer?.cancel();
    _noticeTimer?.cancel();
    _feedbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _waitForSurface() async {
    if (!mounted) throw StateError('Player surface detached');
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) throw StateError('Player surface detached');
  }

  void _onEndClose() {
    if (mounted) unawaited(requestClose());
  }

  void _show() {
    _hideTimer?.cancel();
    if (_controlsLocked) return;
    if (!_controls) setState(() => _controls = true);
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted &&
          session.clock.playing &&
          !_hoverControls &&
          !_popoverActive &&
          !_showingPlaybackInfo &&
          _scrub == null) {
        setState(() => _controls = false);
      }
    });
  }

  void _handlePointerHover(PointerHoverEvent event) {
    final previous = _pointerActivityAnchor;
    final threshold = _controls ? 1.5 : 3.0;
    if (previous != null &&
        (event.localPosition - previous).distance < threshold) {
      return;
    }
    _pointerActivityAnchor = event.localPosition;
    _show();
  }

  bool get _shouldHideCursor =>
      !_controls &&
      !_miniMode &&
      !_controlsLocked &&
      !_popoverActive &&
      !_showingPlaybackInfo &&
      session.clock.playing &&
      !session.loading &&
      session.error == null;

  Future<void> _panel(PlayerPanel panel) async {
    if (_popoverActive || closing) return;
    final restoreEpisodeFocus =
        panel == PlayerPanel.episodes && _episodeFocus.hasFocus;
    Rect? measureAnchor() {
      // The same action can move between a Row and a Wrap. Resolve the
      // current anchor on demand instead of reparenting its semantics subtree.
      final root = _dockAnchor.currentContext;
      if (root == null) return null;
      Element? anchor;
      void visit(Element element) {
        if (anchor != null) return;
        if (element.widget.key == ValueKey(panel)) {
          anchor = element;
        } else {
          element.visitChildren(visit);
        }
      }

      root.visitChildElements(visit);
      final box = anchor?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return null;
      final dock = root.findRenderObject() as RenderBox?;
      final origin = box.localToGlobal(Offset.zero);
      final top = dock?.localToGlobal(Offset.zero).dy ?? origin.dy;
      if (!origin.dx.isFinite || !top.isFinite) return null;
      return Offset(origin.dx, top) & box.size;
    }

    final anchor = measureAnchor();
    if (anchor == null) return;
    setState(() {
      _popoverActive = true;
      _activePanel = panel;
    });
    _show();
    if (panel == PlayerPanel.episodes) {
      _hoverControls = false;
      unawaited(session.refreshQueue());
    } else if (panel != PlayerPanel.settings &&
        panel != PlayerPanel.quality &&
        panel != PlayerPanel.speed) {
      unawaited(session.refreshTracks());
    }
    try {
      await showPlayerPanel(
        context,
        anchor: anchor,
        measureAnchor: panel == PlayerPanel.episodes ? null : measureAnchor,
        panel: panel,
        session: session,
        palette: _palette,
      );
    } finally {
      if (mounted) {
        setState(() {
          _popoverActive = false;
          _activePanel = null;
        });
        _show();
        if (restoreEpisodeFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                !closing &&
                !_popoverActive &&
                ModalRoute.isCurrentOf(context) == true &&
                _episodeFocus.context != null &&
                _episodeFocus.canRequestFocus) {
              _episodeFocus.requestFocus();
            }
          });
        }
      } else {
        _popoverActive = false;
        _activePanel = null;
      }
    }
  }

  void _showNotice(String message) {
    _setNotice(message, PlayerInlineNoticeKind.information);
  }

  void _showErrorNotice(String message) {
    _setNotice(message, PlayerInlineNoticeKind.error);
  }

  void _setNotice(String message, PlayerInlineNoticeKind kind) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() {
      _notice = message;
      _noticeKind = kind;
    });
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _showVolumeHud(double volume) => _showFeedback(volume: volume);

  void _showFeedback({double? volume}) {
    if (!mounted) return;
    _feedbackTimer?.cancel();
    setState(() {
      _volumeHud = volume?.clamp(0, 100).toDouble();
      _rateHud = volume == null;
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 950), () {
      if (!mounted) return;
      setState(() {
        _volumeHud = null;
        _rateHud = false;
      });
    });
  }

  Future<void> _openAdvancedSettings() async {
    if (_popoverActive) return;
    _hidePlaybackInfo();
    setState(() {
      _popoverActive = true;
      _controls = false;
    });
    try {
      await showPlayerBehaviorSettings(context, session, _palette);
    } finally {
      if (mounted) {
        setState(() => _popoverActive = false);
        _show();
      } else {
        _popoverActive = false;
      }
    }
  }

  void _handleKeyboardAction(VideoShortcutAction action) {
    unawaited(_performKeyboardAction(action));
  }

  Future<void> _performKeyboardAction(VideoShortcutAction action) async {
    if (_showingPlaybackInfo &&
        (action == VideoShortcutAction.exitFullscreenOrClose ||
            action == VideoShortcutAction.showPlaybackInfo)) {
      _hidePlaybackInfo();
      return;
    }
    switch (action) {
      case VideoShortcutAction.exitFullscreenOrClose:
        if (_miniMode) {
          await _toggleMiniMode();
        } else if (_fullscreen) {
          await _full();
        } else {
          await requestClose();
        }
      case VideoShortcutAction.closeWindow:
        await requestClose();
      case VideoShortcutAction.captureFrame:
        if (!session.canCaptureFrame || session.capturingFrame) return;
        _show();
        await capturePlayerFrame(session, _showNotice);
      case VideoShortcutAction.openExternal:
        await openExternalPlayer();
      case VideoShortcutAction.cycleABLoopPoint:
        await _cycleABLoop();
      case VideoShortcutAction.clearABLoop:
        await _clearABLoop();
      case VideoShortcutAction.showPlaybackInfo:
        _showPlaybackInfo();
      case VideoShortcutAction.volumeUp:
      case VideoShortcutAction.volumeDown:
      case VideoShortcutAction.mute:
        await session.performKeyboardAction(action);
        if (mounted) _showVolumeHud(session.clock.volume);
      case VideoShortcutAction.speedDown:
      case VideoShortcutAction.speedUp:
      case VideoShortcutAction.resetSpeed:
        await session.performKeyboardAction(action);
        if (!mounted) return;
        if (session.controlError == null && session.engine != null) {
          _showFeedback();
        }
        _show();
      case VideoShortcutAction.toggleFullscreen:
        await _full();
      case VideoShortcutAction.toggleControlsLock:
        _toggleControlsLock();
      case VideoShortcutAction.showAdvancedSettings:
        await _openAdvancedSettings();
      case VideoShortcutAction.toggleMiniMode:
        await _toggleMiniMode();
      default:
        await session.performKeyboardAction(action);
        if (!mounted) return;
        if (action == VideoShortcutAction.toggleCurrentLoop &&
            session.controlError == null) {
          _showNotice(
            session.precision.value.loop.loopCurrentItem
                ? '已开启单片循环'
                : '已关闭单片循环',
          );
        }
        _show();
    }
  }

  Future<void> _cycleABLoop() async {
    _show();
    await session.cycleABLoop();
    if (!mounted || session.controlError != null) return;
    final loop = session.precision.value.loop;
    if (loop.start == null) return;
    _showNotice(
      loop.end == null
          ? 'A-B 循环：A 点 ${formatPrecisionTime(loop.start!)}'
          : 'A-B 循环：${formatPrecisionTime(loop.start!)} - ${formatPrecisionTime(loop.end!)}',
    );
  }

  Future<void> _clearABLoop() async {
    _show();
    await session.clearABLoop();
    if (mounted && session.controlError == null) {
      _showNotice('A-B 循环已清除');
    }
  }

  Future<void> _precisionMenu(Offset position) async {
    _popoverActive = true;
    _show();
    try {
      await showPlayerPrecisionMenu(
        context,
        position: position,
        session: session,
        palette: _palette,
        onNotice: _showNotice,
        onOpenPlaybackInfo: _showPlaybackInfo,
        onOpenExternal: widget.openExternal == null ? null : openExternalPlayer,
      );
    } finally {
      _popoverActive = false;
      if (mounted) _show();
    }
  }

  Future<void> openExternalPlayer() async {
    final openExternal = widget.openExternal;
    if (openExternal == null) return;
    try {
      await openExternal();
    } catch (error) {
      if (!mounted) return;
      _showErrorNotice(
        error is SourceFailure ? error.message : '外部播放器不可用，请检查设置后重试。',
      );
    }
  }

  void _toggleControlsLock() {
    _hideTimer?.cancel();
    setState(() {
      _controlsLocked = !_controlsLocked;
      _controls = !_controlsLocked;
    });
    if (!_controlsLocked) _show();
  }

  void _showPlaybackInfo() {
    if (session.item == null) return;
    _hideTimer?.cancel();
    setState(() {
      _showingPlaybackInfo = true;
      _controls = true;
    });
  }

  void _hidePlaybackInfo() {
    if (!_showingPlaybackInfo) return;
    setState(() => _showingPlaybackInfo = false);
    if (_controlsLocked) {
      setState(() => _controls = false);
    } else {
      _show();
    }
  }

  double get _videoAspectRatio {
    final engine = session.engine;
    if (engine case final VideoAspectEngine aspectEngine) {
      final decoded = aspectEngine.videoAspectRatio;
      if (decoded != null && decoded.isFinite && decoded > 0) return decoded;
    }
    final resolution = session.item?.remote?.resolution;
    if (resolution != null) {
      final match = RegExp(
        r'(\d{2,5})\s*[x×*]\s*(\d{2,5})',
        caseSensitive: false,
      ).firstMatch(resolution);
      final width = double.tryParse(match?.group(1) ?? '');
      final height = double.tryParse(match?.group(2) ?? '');
      if (width != null && height != null && width > 0 && height > 0) {
        return width / height;
      }
    }
    return 16 / 9;
  }

  Future<void> _toggleMiniMode() async {
    final coordinator = widget.windowCoordinator;
    if (coordinator == null || coordinator.busy) return;
    try {
      if (coordinator.miniMode) {
        await coordinator.exitMiniMode();
      } else {
        final entered = await coordinator.enterMiniMode(_videoAspectRatio);
        if (!entered) {
          _showErrorNotice('请先退出全屏，再进入迷你悬浮窗');
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _controlsLocked = false;
        _showingPlaybackInfo = false;
        _controls = true;
      });
      _show();
    } catch (_) {
      if (mounted) _showErrorNotice('无法切换迷你悬浮窗，请重试');
    }
  }

  // Before a surface exists, disabled actions only need their glyph. Keep
  // tooltip, semantics and dimensions, without allocating input animations.
  Widget _dockAction({
    required bool glyphOnly,
    required Widget icon,
    required Widget Function(Widget) button,
  }) {
    if (glyphOnly && session.engine == null && session.error == null) {
      return Semantics(
        button: true,
        enabled: false,
        child: Center(child: icon),
      );
    }
    return button(icon);
  }

  Widget _panelButton(
    String label,
    PlayerSymbol symbol,
    PlayerPanel panel,
    bool enabled,
  ) => Semantics(
    container: true,
    child: Tooltip(
      message: label,
      child: SizedBox(
        key: ValueKey(panel),
        width: _buttonSize,
        height: _buttonSize,
        child: _dockAction(
          glyphOnly: !enabled && _activePanel != panel,
          icon: PlayerSymbolIcon(
            symbol,
            color: enabled ? const Color(0xEBFFFFFF) : const Color(0x61FFFFFF),
            size: _wideFullscreen ? 21 : 18,
          ),
          button: (glyph) => _PlayerDockActionSurface(
            enabled: enabled,
            selected: _activePanel == panel,
            child: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              splashRadius: 16,
              focusNode: panel == PlayerPanel.episodes ? _episodeFocus : null,
              onPressed: enabled ? () => unawaited(_panel(panel)) : null,
              icon: glyph,
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _full() async {
    if (_miniMode) {
      await _toggleMiniMode();
      return;
    }
    try {
      final next = !_fullscreen;
      await widget.setFullscreen(next);
      updateFullscreen(next);
    } catch (_) {
      if (mounted) _showErrorNotice('无法切换全屏，请重试。');
    }
    _show();
  }

  Widget _pictureInput() {
    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Keep one-pointer window dragging separate from trackpad pan/zoom.
      supportedDevices: _miniMode
          ? const {
              PointerDeviceKind.mouse,
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            }
          : null,
      onPanStart: _miniMode
          ? (_) => unawaited(windowManager.startDragging())
          : null,
      onTap: _show,
      onDoubleTap: _miniMode || session.options.gestures.doubleClickFullscreen
          ? () => unawaited(_full())
          : null,
      onSecondaryTapDown: (details) =>
          unawaited(_precisionMenu(details.globalPosition)),
      child: const SizedBox.expand(),
    );
    return PlayerSurfaceGestures(
      key: ValueKey(('player-picture-input', session.item?.identity)),
      session: session,
      active: !closing && !_popoverActive && !session.loading,
      onActivity: _show,
      onVolume: _showVolumeHud,
      onFullscreen: _full,
      child: tappable,
    );
  }

  Future<void> _minimize() => windowManager.minimize();

  void updateFullscreen(bool value) {
    if (!mounted || _fullscreen == value) return;
    setState(() => _fullscreen = value);
  }

  void updateMaximized(bool value) {
    if (!mounted || _maximized == value) return;
    setState(() => _maximized = value);
  }

  Future<void> _toggleMaximize() async {
    final maximized = await windowManager.isMaximized();
    if (maximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
    updateMaximized(!maximized);
    _show();
  }

  // Native close and the main window may request shutdown simultaneously.
  // Both callers must observe the same save/discard decision.
  Future<void> requestClose() =>
      _closeRequest ??= _close().whenComplete(() => _closeRequest = null);

  Future<void> _close() async {
    await session.close();
    if (session.saveError != null && mounted) {
      final leave = await showPlayerDecisionDialog(
        context,
        title: '播放进度未保存',
        message: session.saveError!,
        secondaryLabel: '重试',
        primaryLabel: '仍然关闭',
        palette: _palette,
        destructive: true,
      );
      if (!mounted || leave == null) return;
      if (leave == true) {
        await session.close(discardProgress: true);
      } else {
        await session.close();
        if (session.saveError != null) return;
      }
    }
    if (mounted) await widget.closeWindow();
  }

  Widget _icon(
    String label,
    IconData icon,
    VoidCallback? action, {
    double width = 27,
    Color? color,
    bool chrome = false,
    bool emphasized = false,
    bool danger = false,
  }) => Semantics(
    container: true,
    child: Tooltip(
      message: label,
      child: SizedBox(
        width: width,
        height: emphasized ? 30 : 28,
        child: PlayerControlSurface(
          palette: _palette,
          enabled: action != null,
          chrome: chrome,
          capsule: emphasized,
          danger: danger,
          child: IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            splashRadius: emphasized ? 20 : 14,
            onPressed: action,
            icon: Icon(
              icon,
              size: emphasized ? 18 : 15,
              color:
                  color ??
                  (chrome
                      ? Colors.white.withValues(alpha: .94)
                      : _palette.primary),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dockIcon(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool emphasized = false,
    Key? key,
  }) => Semantics(
    container: true,
    button: true,
    enabled: action != null,
    label: label,
    child: Tooltip(
      message: label,
      child: SizedBox(
        key: key,
        width: emphasized ? _playSize : _buttonSize,
        height: emphasized ? _playSize : _buttonSize,
        child: _dockAction(
          glyphOnly: action == null && !emphasized,
          icon: Icon(
            icon,
            size: emphasized
                ? (_wideFullscreen ? 32 : 28)
                : (_wideFullscreen ? 24 : 21),
            color: action == null
                ? const Color(0x61FFFFFF)
                : emphasized
                ? const Color(0xFF271A09)
                : const Color(0xEBFFFFFF),
          ),
          button: (glyph) => _PlayerDockActionSurface(
            enabled: action != null,
            emphasized: emphasized,
            child: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              splashRadius: emphasized ? 17 : 16,
              onPressed: action,
              icon: glyph,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _windowChrome() {
    final customButtons = !hasNativePlayerWindowButtons;
    return SizedBox(
      key: const ValueKey('player-window-chrome'),
      height: 54,
      child: Row(
        children: [
          Expanded(
            child: DragToMoveArea(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: customButtons ? 20 : 72),
                  child: Row(
                    spacing: 10,
                    children: [
                      Container(
                        width: 3,
                        height: 18,
                        decoration: BoxDecoration(
                          color: playerAccent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          session.item?.cardTitle ?? 'ReelNest',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            shadows: session.engine == null
                                ? null
                                : const [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 10,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (session.item != null && !_controlsLocked)
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black38,
                border: Border.all(color: Colors.white24),
              ),
              child: _dockIcon(
                '播放信息',
                Icons.info_outline_rounded,
                _showPlaybackInfo,
              ),
            ),
          const SizedBox(width: 12),
          if (customButtons) ...[
            _icon(
              '最小化',
              Icons.remove_rounded,
              () => unawaited(_minimize()),
              chrome: true,
            ),
            const SizedBox(width: 7),
            _icon(
              _maximized ? '还原窗口' : '最大化',
              _maximized
                  ? Icons.filter_none_rounded
                  : Icons.crop_square_rounded,
              () => unawaited(_toggleMaximize()),
              chrome: true,
            ),
            const SizedBox(width: 7),
            _icon(
              '关闭播放器',
              Icons.close_rounded,
              () => unawaited(requestClose()),
              chrome: true,
              danger: true,
            ),
            const DragToMoveArea(child: SizedBox(width: 14, height: 54)),
          ],
        ],
      ),
    );
  }

  bool _controlsLayerVisible(VideoClock value) => shouldShowPlayerControlLayer(
    miniMode: _miniMode,
    loading: session.loading,
    hasError: session.error != null,
    controlsLocked: _controlsLocked,
    controlsVisible: _controls,
    playing: value.playing,
  );

  bool _showNetworkSpeed(VideoClock value) => shouldShowPlayerNetworkSpeed(
    miniMode: _miniMode,
    remoteMedia: session.item?.remote != null || session.httpStream,
    localFile: session.filePath != null,
    loading: session.loading,
    hasError: session.error != null,
    controlsLocked: _controlsLocked,
    controlsVisible: _controls,
    playing: value.playing,
  );

  Widget _edgeScrims({required bool visible}) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: const Column(
        children: [
          SizedBox(
            height: 96,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x9C000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
          Spacer(),
          SizedBox(
            height: 156,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xA6000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _loadingOverlay() => Center(
    child: IgnorePointer(
      child: Semantics(
        key: const ValueKey('player-loading-overlay'),
        liveRegion: true,
        excludeSemantics: true,
        label: '正在打开视频，正在准备播放画面',
        child: PlayerPanelSurface(
          palette: _palette,
          radius: 20,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                // Keep spinner ticks from repainting the panel and its text.
                RepaintBoundary(
                  child: SizedBox.square(
                    dimension: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: _palette.accent,
                      backgroundColor: _palette.trackBase,
                    ),
                  ),
                ),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '正在打开视频',
                        style: TextStyle(
                          color: _palette.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!_miniMode)
                        Text(
                          '正在准备播放画面…',
                          style: TextStyle(
                            color: _palette.secondary,
                            fontSize: 12,
                          ),
                        ),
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

  Widget _errorOverlay(String message) {
    final size = MediaQuery.sizeOf(context);
    final compact = _miniMode || size.height < 440;
    final external = widget.openExternal != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        _miniMode ? 4 : 48,
        16,
        _miniMode ? 62 : (size.height * .3).clamp(80.0, 174.0),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: PlayerPanelSurface(
            palette: _palette,
            child: Semantics(
              key: const ValueKey('player-error-overlay'),
              liveRegion: true,
              child: SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.all(compact ? 10 : 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: compact ? 6 : 12,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        Icon(
                          Icons.play_disabled_rounded,
                          size: 22,
                          color: _palette.accent,
                        ),
                        Flexible(
                          child: Text(
                            '内置播放器无法播放',
                            style: TextStyle(
                              color: _palette.primary,
                              fontWeight: FontWeight.w600,
                              fontSize: compact ? 14 : 17,
                            ),
                          ),
                        ),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: compact ? 54 : 112,
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _palette.secondary,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      key: ValueKey(
                        external
                            ? 'open-error-with-system-player'
                            : 'retry-built-in-playback',
                      ),
                      onPressed: () => unawaited(
                        external
                            ? openExternalPlayer()
                            : session.open(
                                session.item?.identity ?? widget.identity,
                              ),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(92, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        backgroundColor: _palette.accent,
                        foregroundColor: Colors.black,
                        shape: const StadiumBorder(),
                      ),
                      icon: Icon(
                        external
                            ? Icons.open_in_new_rounded
                            : Icons.refresh_rounded,
                        size: 17,
                      ),
                      label: Text(external ? '用外部播放器打开' : '重试'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _noticeOverlay() => Align(
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.only(top: 58),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          reverseDuration: const Duration(milliseconds: 120),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -.2),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: _notice == null
              ? const SizedBox.shrink(key: ValueKey('player-notice-empty'))
              : PlayerPanelSurface(
                  key: ValueKey(_notice),
                  palette: _palette,
                  radius: 16,
                  liveMaterial: true,
                  shadowRadius: 12,
                  shadowOffset: const Offset(0, 5),
                  child: SizedBox(
                    height: 32,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 7,
                        children: [
                          Icon(
                            switch (_noticeKind) {
                              PlayerInlineNoticeKind.information =>
                                Icons.info_outline_rounded,
                              PlayerInlineNoticeKind.warning =>
                                Icons.warning_amber_rounded,
                              PlayerInlineNoticeKind.error =>
                                Icons.error_outline_rounded,
                            },
                            color: switch (_noticeKind) {
                              PlayerInlineNoticeKind.information => const Color(
                                0xFF7CB7FF,
                              ),
                              PlayerInlineNoticeKind.warning => const Color(
                                0xFFFFC66D,
                              ),
                              PlayerInlineNoticeKind.error => const Color(
                                0xFFFF8E8E,
                              ),
                            },
                            size: 15,
                          ),
                          Text(
                            _notice!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _palette.primary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ),
  );

  Widget _feedbackOverlay() {
    final volume = _volumeHud;
    return Center(
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          reverseDuration: const Duration(milliseconds: 180),
          child: _rateHud
              ? ValueListenableBuilder<double>(
                  key: const ValueKey('player-rate-hud'),
                  valueListenable: session.playbackRate,
                  builder: (_, rate, _) => _feedbackPill(
                    '播放倍速',
                    Icons.speed_rounded,
                    formatPlayerRate(rate),
                  ),
                )
              : volume == null
              ? const SizedBox.shrink(key: ValueKey('player-volume-hud-empty'))
              : KeyedSubtree(
                  key: const ValueKey('player-volume-hud'),
                  child: _feedbackPill(
                    '音量',
                    volume == 0
                        ? Icons.volume_off_rounded
                        : volume < 50
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded,
                    '${volume.round()}%',
                    progress: volume / 100,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _feedbackPill(
    String label,
    IconData icon,
    String text, {
    double? progress,
  }) => Semantics(
    liveRegion: true,
    excludeSemantics: true,
    label: '$label $text',
    child: PlayerPanelSurface(
      palette: _palette,
      radius: 24,
      liveMaterial: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Icon(icon, size: 20, color: _palette.accent),
            if (progress != null)
              SizedBox(
                width: _miniMode ? 72 : 116,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  color: _palette.accent,
                  backgroundColor: _palette.trackBase,
                  borderRadius: BorderRadius.circular(4),
                ),
              )
            else
              Text(
                label,
                style: TextStyle(color: _palette.secondary, fontSize: 13),
              ),
            SizedBox(
              width: 52,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  text,
                  style: TextStyle(
                    color: _palette.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  static final _lockBlur = ImageFilter.blur(sigmaX: 22, sigmaY: 22);
  static final _lockShadows = [
    BoxShadow(
      color: Colors.black.withValues(alpha: .34),
      blurRadius: 16,
      spreadRadius: -4,
      offset: const Offset(0, 6),
    ),
  ];

  Widget _controlsLockOverlay() => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.only(right: 16),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: _controls || _controlsLocked ? 1 : 0,
        child: IgnorePointer(
          ignoring: !_controls && !_controlsLocked,
          child: Semantics(
            key: const ValueKey('player-controls-lock'),
            container: true,
            button: true,
            toggled: _controlsLocked,
            label: _controlsLocked ? '显示控制栏' : '锁定控制栏',
            child: Tooltip(
              message: _controlsLocked ? '显示控制栏' : '锁定控制栏',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: session.engine == null ? null : _lockShadows,
                ),
                child: ClipOval(
                  child: BackdropFilter(
                    enabled: session.engine != null,
                    filter: _lockBlur,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xC91C2026), Color(0xE80B0D11)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: SizedBox.square(
                        dimension: 36,
                        child: _PlayerDockActionSurface(
                          enabled: true,
                          emphasized: _controlsLocked,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            splashRadius: 18,
                            onPressed: _toggleControlsLock,
                            icon: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              switchInCurve: Curves.easeOutBack,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: ScaleTransition(
                                      scale: Tween<double>(
                                        begin: .76,
                                        end: 1,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                              child: Icon(
                                _controlsLocked
                                    ? Icons.lock_rounded
                                    : Icons.lock_open_rounded,
                                key: ValueKey(_controlsLocked),
                                size: 19,
                                color: _controlsLocked
                                    ? const Color(0xFFFFFFFF)
                                    : const Color(0xEBFFFFFF),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _miniModeOverlay(VideoClock value) {
    final visible = _controls || !value.playing;
    final total = value.duration.inMilliseconds;
    final elapsed = value.position.inMilliseconds;
    final showTime = total > 0 && !session.loading && session.error == null;
    return AnimatedOpacity(
      key: const ValueKey('player-mini-mode-controls'),
      duration: const Duration(milliseconds: 160),
      opacity: visible ? 1 : 0,
      child: ExcludeFocus(
        excluding: !visible,
        child: IgnorePointer(
          ignoring: !visible,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: PlayerPanelSurface(
                palette: _palette,
                radius: 22,
                liveMaterial: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      _icon(
                        value.playing ? '暂停' : '播放',
                        value.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        () => unawaited(session.toggle()),
                        width: 34,
                        emphasized: true,
                      ),
                      if (showTime)
                        Flexible(
                          child: SizedBox(
                            width: 108,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${formatVideoTime(value.position)} / ${formatVideoTime(value.duration)}',
                                    style: TextStyle(
                                      color: _palette.primary,
                                      fontSize: 11,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                LinearProgressIndicator(
                                  key: const ValueKey('player-mini-progress'),
                                  value: (elapsed / total).clamp(0.0, 1.0),
                                  minHeight: 3,
                                  color: _palette.accent,
                                  backgroundColor: _palette.trackBase,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ],
                            ),
                          ),
                        ),
                      _icon(
                        '还原窗口',
                        Icons.open_in_full_rounded,
                        () => unawaited(_toggleMiniMode()),
                        width: 32,
                      ),
                      _icon(
                        '关闭播放器',
                        Icons.close_rounded,
                        () => unawaited(requestClose()),
                        width: 32,
                        danger: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PlayerShortcutRouter(
    session: session,
    enabled: !closing,
    onAction: _handleKeyboardAction,
    onSeekForwardHold: (holding) =>
        unawaited(session.setKeyboardSeekForwardHold(holding)),
    child: TooltipTheme(
      key: const ValueKey('player-tooltip-theme'),
      data: playerTooltipTheme,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: AnimatedBuilder(
            animation: Listenable.merge([
              session,
              if (widget.windowCoordinator != null) widget.windowCoordinator!,
            ]),
            builder: (context, _) => MouseRegion(
              key: const ValueKey('player-interaction-region'),
              cursor: _shouldHideCursor
                  ? SystemMouseCursors.none
                  : SystemMouseCursors.basic,
              onEnter: (event) {
                _pointerActivityAnchor = event.localPosition;
                _show();
              },
              onHover: _handlePointerHover,
              onExit: (_) => _pointerActivityAnchor = null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF0A1119),
                          Color(0xFF000000),
                          Color(0xFF050A11),
                        ],
                        stops: [0, .52, 1],
                      ),
                    ),
                  ),
                  if (session.engine != null) session.engine!.surface(),
                  _pictureInput(),
                  _edgeScrims(
                    visible:
                        !_miniMode &&
                        !_controlsLocked &&
                        (_controls ||
                            !session.clock.playing ||
                            session.loading ||
                            session.error != null),
                  ),
                  if (session.loading) _loadingOverlay(),
                  if (session.error != null) _errorOverlay(session.error!),
                  if (!_miniMode)
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      opacity:
                          _controls || session.loading || session.error != null
                          ? 1
                          : 0,
                      child: IgnorePointer(
                        ignoring:
                            !_controls &&
                            !session.loading &&
                            session.error == null,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: _windowChrome(),
                        ),
                      ),
                    ),
                  ListenableBuilder(
                    listenable: _controlTick,
                    builder: (context, _) {
                      final value = session.timeline.value;
                      if (!_showNetworkSpeed(value)) {
                        return const PlayerNetworkSpeedHud(
                          visible: false,
                          bytesPerSecond: null,
                        );
                      }
                      return PlayerNetworkSpeedHud(
                        visible: true,
                        bytesPerSecond: session.loading || session.error != null
                            ? null
                            : value.networkBytesPerSecond,
                      );
                    },
                  ),
                  _noticeOverlay(),
                  _feedbackOverlay(),
                  if (!_miniMode && _activePanel != PlayerPanel.episodes)
                    _controlsLockOverlay(),
                  if (!_miniMode && _activePanel != PlayerPanel.episodes)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          8,
                          18,
                          (MediaQuery.sizeOf(context).height * .06).clamp(
                            12.0,
                            56.0,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 14,
                          children: [
                            PlayerMarkerSkipPrompt(
                              session: session,
                              palette: _palette,
                            ),
                            if (!_deferInitialDock ||
                                session.engine != null ||
                                session.error != null)
                              _timelineControls(),
                          ],
                        ),
                      ),
                    ),
                  if (_miniMode)
                    ListenableBuilder(
                      listenable: _controlTick,
                      builder: (context, _) =>
                          _miniModeOverlay(session.timeline.value),
                    ),
                  if (!_miniMode &&
                      _showingPlaybackInfo &&
                      session.item != null)
                    PlayerPlaybackInfoOverlay(
                      session: session,
                      palette: _palette,
                      onDismiss: _hidePlaybackInfo,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  // No video pixels exist to blur until the engine is attached.
  static final _dockShadow = BoxDecoration(
    borderRadius: BorderRadius.circular(27),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: .44),
        blurRadius: 24,
        spreadRadius: -7,
        offset: const Offset(0, 10),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: .22),
        blurRadius: 8,
        offset: const Offset(0, 3),
      ),
    ],
  );
  static const _dockRadius = BorderRadius.all(Radius.circular(27));
  static final _dockBlur = ImageFilter.blur(sigmaX: 30, sigmaY: 30);
  static const _dockFill = DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xDA302B27), Color(0xEA151210)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: _dockRadius,
    ),
  );

  Widget _timelineControls() {
    // Only reuse within this parent build. A pause, reveal or change of
    // session/layout rebuilds from the latest clock and precision values.
    Widget? hidden;
    Widget? transport;
    ({bool playing, bool muted, bool seek, bool markers, bool ready})? last;

    return ListenableBuilder(
      listenable: Listenable.merge([_controlTick, session.precision]),
      builder: (context, _) {
        final value = session.timeline.value;
        final visible = _controlsLayerVisible(value);
        if (!visible && hidden != null) return hidden!;
        final precision = session.precision.value;
        final ready =
            !session.loading && session.error == null && session.engine != null;
        final state = (
          playing: value.playing,
          muted: value.volume == 0,
          seek: ready && value.duration > Duration.zero,
          markers: precision.identity != null,
          ready: ready,
        );
        // Seeking and speed changes have their own listeners. Keep the button
        // subtree stable across position ticks, never across parent builds.
        if (state != last) {
          transport = _transport(value, ready, state.seek, precision);
          last = state;
        }
        final layer = AnimatedOpacity(
          key: const ValueKey('player-controls-layer'),
          duration: const Duration(milliseconds: 160),
          opacity: visible ? 1 : 0,
          child: IgnorePointer(
            ignoring: !visible,
            child: ExcludeFocus(
              excluding: !visible,
              child: _bar(value, precision, state.seek, transport!),
            ),
          ),
        );
        hidden = visible ? null : layer;
        return layer;
      },
    );
  }

  Widget _transport(
    VideoClock value,
    bool ready,
    bool canSeek,
    PlaybackTimelineState precision,
  ) {
    final leading = <Widget>[
      _panelButton(
        '音量',
        value.volume == 0 ? PlayerSymbol.muted : PlayerSymbol.speaker,
        PlayerPanel.volume,
        ready,
      ),
      SizedBox(
        key: const ValueKey(PlayerPanel.speed),
        width: 50,
        height: _buttonSize,
        child: _PlayerDockActionSurface(
          enabled: ready,
          selected: _activePanel == PlayerPanel.speed,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: _palette.primary,
            ),
            onPressed: ready
                ? () => unawaited(_panel(PlayerPanel.speed))
                : null,
            child: Tooltip(
              message: '播放倍速',
              child: ValueListenableBuilder<double>(
                valueListenable: session.playbackRate,
                builder: (_, rate, _) => FittedBox(
                  child: Text(
                    formatPlayerRate(rate),
                    style: TextStyle(
                      color: rate == 1 ? _palette.primary : _palette.accent,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      _panelButton(
        '章节与播放标记',
        PlayerSymbol.bookmark,
        PlayerPanel.markers,
        canSeek && precision.identity != null,
      ),
      _panelButton('播放器设置', PlayerSymbol.settings, PlayerPanel.settings, ready),
      if (widget.windowCoordinator != null)
        _dockIcon(
          '迷你悬浮窗',
          Icons.picture_in_picture_alt_rounded,
          () => unawaited(_toggleMiniMode()),
          key: const ValueKey('player-mini-mode-dock'),
        ),
    ];
    final transport = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _transportGap,
      children: [
        _dockIcon(
          '上一集',
          Icons.skip_previous,
          ready ? () => unawaited(session.adjacent(-1)) : null,
        ),
        _dockIcon(
          '后退 10 秒',
          Icons.replay_10_rounded,
          canSeek
              ? () => _handleKeyboardAction(VideoShortcutAction.seekBackwardTen)
              : null,
        ),
        _dockIcon(
          '播放/暂停',
          value.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ready ? () => unawaited(session.toggle()) : null,
          emphasized: true,
        ),
        _dockIcon(
          '前进 10 秒',
          Icons.forward_10_rounded,
          canSeek
              ? () => _handleKeyboardAction(VideoShortcutAction.seekForwardTen)
              : null,
        ),
        _dockIcon(
          '下一集',
          Icons.skip_next,
          ready ? () => unawaited(session.adjacent(1)) : null,
        ),
      ],
    );
    final trailing = <Widget>[
      if (session.qualityOptions.length > 1)
        _panelButton('画质', PlayerSymbol.quality, PlayerPanel.quality, ready),
      _panelButton('字幕', PlayerSymbol.subtitle, PlayerPanel.subtitles, ready),
      _panelButton('音轨', PlayerSymbol.audio, PlayerPanel.audio, ready),
      if (session.queue.directoryItems.length > 1)
        _panelButton(
          '剧集列表',
          PlayerSymbol.episodes,
          PlayerPanel.episodes,
          ready,
        ),
      _dockIcon(
        _fullscreen ? '退出全屏' : '全屏',
        _fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
        () => unawaited(_full()),
      ),
    ];
    return LayoutBuilder(
      builder: (_, constraints) {
        // Both groups get the same space to keep Play at the window centre.
        double groupWidth(int count) =>
            count * _buttonSize + (count - 1) * 4 + 10;
        final left = groupWidth(leading.length) + (50 - _buttonSize);
        final right = groupWidth(trailing.length);
        final centre = 4 * _buttonSize + _playSize + 4 * _transportGap;
        if (constraints.maxWidth <
            centre + 2 * ((left > right ? left : right) + 6)) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              transport,
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 5,
                runSpacing: 4,
                children: [...leading, ...trailing],
              ),
            ],
          );
        }
        Widget group(List<Widget> controls, String key, Alignment alignment) =>
            Expanded(
              child: Align(
                alignment: alignment,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .065),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .06),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      key: ValueKey(key),
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: controls,
                    ),
                  ),
                ),
              ),
            );
        return Row(
          children: [
            group(leading, 'player-leading-actions', Alignment.centerLeft),
            transport,
            group(trailing, 'player-trailing-actions', Alignment.centerRight),
          ],
        );
      },
    );
  }

  Widget _bar(
    VideoClock value,
    PlaybackTimelineState precision,
    bool canSeek,
    Widget transport,
  ) {
    final duration = value.duration.inMilliseconds.toDouble();
    final position = (_scrub ?? value.position.inMilliseconds.toDouble()).clamp(
      0.0,
      duration > 0 ? duration : 1.0,
    );
    return MouseRegion(
      onEnter: (_) {
        _hoverControls = true;
        _show();
      },
      onExit: (_) {
        _hoverControls = false;
        _show();
      },
      child: ConstrainedBox(
        key: const ValueKey('player-control-dock'),
        constraints: const BoxConstraints(maxWidth: 990),
        child: DecoratedBox(
          key: _dockAnchor,
          decoration: session.engine == null
              ? const BoxDecoration()
              : _dockShadow,
          child: CustomPaint(
            foregroundPainter: PlayerGradientBorderPainter(
              start: Colors.white.withValues(alpha: .22),
              end: Colors.white.withValues(alpha: .055),
              radius: 27,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: session.engine == null
                      ? _dockFill
                      : ClipRRect(
                          borderRadius: _dockRadius,
                          child: BackdropFilter(
                            filter: _dockBlur,
                            child: _dockFill,
                          ),
                        ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (value.buffering &&
                          !session.loading &&
                          session.error == null)
                        Semantics(
                          liveRegion: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 7,
                            children: [
                              ExcludeSemantics(
                                child: SizedBox.square(
                                  dimension: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    color: _palette.accent,
                                  ),
                                ),
                              ),
                              Text(
                                '正在缓冲…',
                                style: TextStyle(
                                  color: _palette.primary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (session.saveError != null)
                        Text(
                          session.saveError!,
                          style: const TextStyle(
                            color: Colors.orange,
                            fontSize: 11,
                          ),
                        ),
                      if (session.syncError != null)
                        Text(
                          session.syncError!,
                          style: const TextStyle(
                            color: Colors.orange,
                            fontSize: 11,
                          ),
                        ),
                      if (session.cacheWarning != null)
                        Text(
                          session.cacheWarning!,
                          style: const TextStyle(
                            color: Colors.orange,
                            fontSize: 11,
                          ),
                        ),
                      if (session.controlError != null)
                        Text(
                          session.controlError!,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .70),
                            fontSize: 11,
                          ),
                        ),
                      if (session.transitionMessage != null)
                        Text(
                          session.transitionMessage!,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .70),
                            fontSize: 11,
                          ),
                        ),
                      SizedBox(
                        height: 24,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 54,
                              child: Text(
                                formatVideoTime(
                                  Duration(milliseconds: position.toInt()),
                                ),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: .84),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 5,
                                  activeTrackColor: playerAccent,
                                  inactiveTrackColor: Colors.white.withValues(
                                    alpha: .17,
                                  ),
                                  thumbColor: playerAccent,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                    elevation: 1,
                                    pressedElevation: 3,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12,
                                  ),
                                  overlayColor: playerAccent.withValues(
                                    alpha: .12,
                                  ),
                                ),
                                child: PlayerTimelineScrubber(
                                  key: ValueKey(session.item?.identity),
                                  duration: value.duration,
                                  position: position,
                                  enabled: canSeek,
                                  mode:
                                      session.options.videoScrubberPreviewMode,
                                  palette: _palette,
                                  previewLoader:
                                      (
                                        time, {
                                        required coarse,
                                        required prefetch,
                                        required cancellation,
                                      }) async => (await session.requestPreview(
                                        time: time,
                                        duration: value.duration,
                                        coarse: coarse,
                                        cancellation: cancellation,
                                        prefetch: prefetch,
                                      ))?.bytes,
                                  onChangeStart: (v) {
                                    _show();
                                    setState(() => _scrub = v);
                                  },
                                  onChanged: (v) => setState(() => _scrub = v),
                                  onChangeEnd: (v) {
                                    setState(() => _scrub = null);
                                    unawaited(
                                      session.seek(
                                        Duration(milliseconds: v.toInt()),
                                      ),
                                    );
                                    _show();
                                  },
                                  overlay: PlayerTimelineMarkers(
                                    duration: value.duration,
                                    state: precision,
                                    palette: const PlayerPalette(
                                      lightContent: true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            SizedBox(
                              width: 60,
                              child: Tooltip(
                                message: '点击切换剩余 / 总时长',
                                child: TextButton(
                                  key: const ValueKey(
                                    'player-timeline-trailing-time',
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(50, 24),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    foregroundColor: Colors.white.withValues(
                                      alpha: .84,
                                    ),
                                  ),
                                  onPressed: canSeek
                                      ? () => unawaited(
                                          session.changeOptions(
                                            (options) => options.copyWith(
                                              showRemainingTime:
                                                  !options.showRemainingTime,
                                            ),
                                          ),
                                        )
                                      : null,
                                  child: Text(
                                    session.options.showRemainingTime
                                        ? '-${formatVideoTime(Duration(milliseconds: (duration - position).clamp(0, duration).round()))}'
                                        : formatVideoTime(value.duration),
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: .84,
                                      ),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      transport,
                    ],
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

class PlayerNetworkSpeedHud extends StatelessWidget {
  const PlayerNetworkSpeedHud({
    required this.visible,
    required this.bytesPerSecond,
    super.key,
  });

  final bool visible;
  final int? bytesPerSecond;

  @override
  Widget build(BuildContext context) {
    final label = formatPlayerNetworkSpeed(bytesPerSecond);
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 64, right: 18),
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            reverseDuration: const Duration(milliseconds: 120),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, -.14),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: visible
                ? Semantics(
                    key: const ValueKey('player-network-speed-hud'),
                    liveRegion: true,
                    label: '当前下载速度 $label',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        const Icon(
                          Icons.download_rounded,
                          size: 15,
                          color: Color(0xD9FFFFFF),
                          shadows: [
                            Shadow(
                              color: Color(0xE6000000),
                              blurRadius: 9,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        Text(
                          label,
                          key: const ValueKey('player-network-speed-label'),
                          style: const TextStyle(
                            color: Color(0xD9FFFFFF),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                            shadows: [
                              Shadow(
                                color: Color(0xF0000000),
                                blurRadius: 9,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(
                    key: ValueKey('player-network-speed-hidden'),
                  ),
          ),
        ),
      ),
    );
  }
}

class _PlayerDockActionSurface extends StatefulWidget {
  const _PlayerDockActionSurface({
    required this.enabled,
    required this.child,
    this.selected = false,
    this.emphasized = false,
  });

  final bool enabled;
  final bool selected;
  final bool emphasized;
  final Widget child;

  @override
  State<_PlayerDockActionSurface> createState() =>
      _PlayerDockActionSurfaceState();
}

class _PlayerDockActionSurfaceState extends State<_PlayerDockActionSurface> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && (_hovered || _focused || _pressed);
    final background = widget.emphasized
        ? active
              ? const Color(0xFFFFCD7A)
              : playerAccent
        : widget.selected
        ? playerAccent.withValues(alpha: .22)
        : active
        ? Colors.white.withValues(alpha: _pressed ? .16 : .11)
        : Colors.transparent;
    final border = widget.emphasized
        ? playerAccent.withValues(alpha: .46)
        : widget.selected
        ? Colors.white.withValues(alpha: .28)
        : _focused
        ? Colors.white.withValues(alpha: .24)
        : Colors.transparent;
    final scale = _pressed
        ? .94
        : widget.emphasized && _hovered
        ? 1.045
        : _hovered
        ? 1.025
        : 1.0;
    final radius = BorderRadius.circular(999);
    return Focus(
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: widget.enabled ? (_) => setState(() => _hovered = true) : null,
        onExit: widget.enabled
            ? (_) => setState(() {
                _hovered = false;
                _pressed = false;
              })
            : null,
        child: Listener(
          onPointerDown: widget.enabled
              ? (_) => setState(() => _pressed = true)
              : null,
          onPointerUp: widget.enabled
              ? (_) => setState(() => _pressed = false)
              : null,
          onPointerCancel: widget.enabled
              ? (_) => setState(() => _pressed = false)
              : null,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: widget.enabled ? 1 : .48,
              duration: const Duration(milliseconds: 140),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: radius,
                  border: Border.all(color: border, width: 1),
                  boxShadow: widget.emphasized
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .30),
                            blurRadius: active ? 12 : 8,
                            spreadRadius: -2,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : widget.selected
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .14),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : const [],
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Material(
                    color: Colors.transparent,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String formatVideoTime(Duration duration) {
  final total = duration.inSeconds.clamp(0, 1 << 32);
  final seconds = (total % 60).toString().padLeft(2, '0');
  final minutes = ((total ~/ 60) % 60).toString().padLeft(2, '0');
  return total >= 3600
      ? '${total ~/ 3600}:$minutes:$seconds'
      : '${total ~/ 60}:$seconds';
}
