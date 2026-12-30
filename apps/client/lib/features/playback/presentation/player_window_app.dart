import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../../domain/media_source.dart';
import '../../../platform/player_window_gateway.dart'
    show hasNativePlayerWindowButtons;
import '../../../player/media_kit_video_engine.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../player/video_engine.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../vault/application/vault_controller.dart';
import '../application/playback_providers.dart';
import '../application/playback_session.dart';
import '../application/external_playback_service.dart';
import '../application/transient_playback_providers.dart';
import '../application/external_playback_providers.dart';
import '../domain/transient_playback_target.dart';
import 'video_player_page.dart';
import 'transient_playback_controls.dart';
import 'player_window_coordinator.dart';

// Only the macOS engine and its window survive the media_kit disposal delay.
// Every open mounts a fresh root scope, including a new database and session.
class PlayerWindowHost {
  PlayerWindowHost(this.window, this.scope);

  final WindowController window;
  final Widget Function(Widget child) scope;
  Timer? _expiry;
  bool _retiring = false;
  late final String _owner;

  void start(Map<String, dynamic> arguments) {
    _owner = arguments['mainWindowId'] as String;
    _mount(arguments);
  }

  void _mount(Map<String, dynamic> arguments) {
    runApp(
      KeyedSubtree(
        key: UniqueKey(),
        child: scope(
          PlayerWindowApp(
            window: window,
            arguments: arguments,
            onIdle: Platform.isMacOS ? _park : null,
          ),
        ),
      ),
    );
  }

  Future<void> _park() async {
    await window.hide();
    runApp(const SizedBox.shrink());
    // Let the old ProviderScope and player page unmount before the reusable
    // window enters its grace period. This keeps the native player and its
    // subscriptions from surviving until the eventual window retirement.
    try {
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(seconds: 1),
      );
    } catch (_) {
      // Window parking must remain best-effort if a frame is unavailable.
    }
    await window.setWindowMethodHandler(_handleIdle);
    _expiry = Timer(
      const Duration(milliseconds: 5500),
      () => _retire(drained: true),
    );
  }

  Future<dynamic> _handleIdle(MethodCall call) async {
    if (call.method == 'close') {
      await _retire();
      return true;
    }
    if (call.method == 'status') {
      return {
        'idle': _expiry != null,
        'retiring': _retiring,
        'closing': _expiry == null,
        'visible': await windowManager.isVisible(),
      };
    }
    if (call.method != 'play') return null;
    if (_retiring || _expiry == null) return false;
    final arguments = Map<String, dynamic>.from(call.arguments as Map);
    if (arguments['mainWindowId'] != _owner) return false;
    _expiry!.cancel();
    _expiry = null;
    _mount(arguments);
    return true;
  }

  Future<void> _retire({bool drained = false}) async {
    if (_retiring) return;
    _retiring = true;
    _expiry?.cancel();
    _expiry = null;
    await windowManager.setPreventClose(false);
    try {
      if (drained) {
        await const MethodChannel('reelnest/player_window')
            .invokeMethod<void>('drained');
      }
    } on PlatformException {
      // Native close keeps the controller alive for the full grace period.
    } on MissingPluginException {
      // Older runners use the same conservative close path.
    } finally {
      await _unregisterWindowHandler(window);
      await _closeCommittedWindow();
    }
  }
}

class PlayerWindowApp extends ConsumerStatefulWidget {
  const PlayerWindowApp({
    required this.window,
    required this.arguments,
    this.onIdle,
    super.key,
  });
  final WindowController window;
  final Map<String, dynamic> arguments;
  final Future<void> Function()? onIdle;
  @override
  ConsumerState<PlayerWindowApp> createState() => _PlayerWindowAppState();
}

class _PlayerWindowAppState extends ConsumerState<PlayerWindowApp>
    with WindowListener {
  final _page = GlobalKey<VideoPlayerPageState>();
  final _diagnostics = PlaybackDiagnostics();
  late final PlaybackSession _session;
  late final StreamSubscription<String> _policyChanges;
  late final PlayerWindowCoordinator _windowCoordinator;
  late final MediaIdentity _initial;
  TransientPlaybackTarget? _initialTransient;
  bool _destroyed = false;
  bool _policyCancelled = false;
  bool _forceClose = false;
  bool _sensitive = false;
  final _vaultChannelReady = Completer<void>();
  int _vaultGeneration = 0;
  MediaIdentity? _notifiedIdentity;
  Future<void>? _identityRefresh;
  final _playedSourceIds = <String>{};
  Timer? _rememberWindowTimer;
  Future<void> _windowGeometry = Future.value();
  MediaIdentity? _windowGeometryIdentity;
  double? _windowGeometryAspect;
  bool _windowConfigured = false;
  bool _surfaceReady = !Platform.isMacOS;
  @override
  void initState() {
    super.initState();
    _sensitive = widget.arguments['transient'] != null;
    _initial = _identity(widget.arguments);
    if (widget.arguments['transient'] is Map) {
      _initialTransient = TransientPlaybackTarget.fromJson(
        Map<String, dynamic>.from(widget.arguments['transient'] as Map),
      );
    }
    final connections = ref.read(embyConnectionProvider);
    _policyChanges = connections.policyChanges.listen((sourceId) {
      if (!_destroyed) unawaited(_sendToMain('remotePolicyChanged', sourceId));
    });
    _session = PlaybackSession(
      sources: ref.read(sourceRepositoryProvider),
      records: ref.read(playbackRepositoryProvider),
      warmEmbyEngine: Platform.isMacOS,
      createEngine: () => Platform.isMacOS && mounted && !_destroyed
          ? MediaKitVideoEngine.forWindow(View.of(context).physicalSize)
          : MediaKitVideoEngine(),
      emby: connections,
      cache: ref.read(embyCacheProvider),
      diagnostics: _diagnostics,
      onCheckpoint: (id) {
        if (_destroyed || _session.hasPrivateMedia) return;
        unawaited(
          _sendToMain('playbackCheckpoint', {
            'sourceId': id.sourceId,
            'localId': id.localId,
          }),
        );
      },
      authorizeVault: _authorizeVault,
    );
    _windowCoordinator = PlayerWindowCoordinator(
      const DesktopPlayerWindowGateway(),
    );
    _session.addListener(_onPlaybackChanged);
    _session.timeline.addListener(_onTimelineChanged);
    windowManager.addListener(this);
    unawaited(
      _configure().whenComplete(_attachSurface).catchError((
        Object error,
        StackTrace stack,
      ) {
        _diagnostics.begin().failure(
          'window_configuration_failed',
          error,
          stack,
        );
      }),
    );
  }

  // Commit a plain frame at the presented AppKit size before creating the
  // media_kit texture. The Flutter engine still renders during configuration.
  Future<void> _attachSurface() async {
    if (_surfaceReady || _destroyed || !mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && !_destroyed) setState(() => _surfaceReady = true);
  }

  void _onPlaybackChanged() {
    _sensitive |= _session.hasPrivateMedia || _session.transientTarget != null;
    if (_windowCoordinator.preferredAlwaysOnTop !=
        _session.options.alwaysOnTop) {
      unawaited(
        _windowCoordinator
            .setPreferredAlwaysOnTop(_session.options.alwaysOnTop)
            .catchError((_) {}),
      );
    }
    final identity = _session.item?.identity;
    if (identity != null && !isTransientPlayback(identity)) {
      _playedSourceIds.add(identity.sourceId);
    }
    if (!_session.loading &&
        _session.error == null &&
        identity != null &&
        identity != _notifiedIdentity) {
      _notifiedIdentity = identity;
      _identityRefresh = _notifyMain();
    }
    _syncWindowGeometry();
  }

  int _soakUpdates = 0, _soakBufferStarts = 0;
  bool _soakBuffering = false;

  void _onTimelineChanged() {
    if (const bool.fromEnvironment('REELNEST_SOAK')) {
      _soakUpdates++;
      final buffering = _session.clock.buffering;
      if (buffering && !_soakBuffering) _soakBufferStarts++;
      _soakBuffering = buffering;
    }
    _syncWindowGeometry();
  }

  double _resolvedVideoAspect() {
    final engine = _session.engine;
    if (engine case final VideoAspectEngine aspectEngine) {
      final decoded = aspectEngine.videoAspectRatio;
      if (decoded != null && decoded.isFinite && decoded > 0) return decoded;
    }
    final resolution = _session.item?.remote?.resolution;
    final match = resolution == null
        ? null
        : RegExp(r'(\d{2,5})\s*[x×*]\s*(\d{2,5})').firstMatch(resolution);
    final width = double.tryParse(match?.group(1) ?? '');
    final height = double.tryParse(match?.group(2) ?? '');
    if (width != null && height != null && width > 0 && height > 0) {
      return width / height;
    }
    return 16 / 9;
  }

  void _syncWindowGeometry() {
    if (!_windowConfigured || _destroyed) return;
    final identity = _session.item?.identity;
    if (identity == null) return;
    final aspect = _resolvedVideoAspect();
    final sameItem = identity == _windowGeometryIdentity;
    final sameAspect =
        _windowGeometryAspect != null &&
        (_windowGeometryAspect! - aspect).abs() < (sameItem ? .018 : .001);
    if (sameItem && sameAspect) return;
    _windowGeometryIdentity = identity;
    _windowGeometryAspect = aspect;
    _windowGeometry = _windowGeometry
        .then((_) async {
          if (!_destroyed) await _windowCoordinator.applyMediaAspect(aspect);
        })
        .catchError((Object error, StackTrace stack) {
          _diagnostics.begin().failure(
            'window_aspect_update_failed',
            error,
            stack,
          );
        });
  }

  MediaIdentity _identity(Map<String, dynamic> args) => (
    sourceId: args['sourceId'] as String,
    localId: args['localId'] as String,
  );
  Future<bool> _authorizeVault(MediaIdentity identity) async {
    final generation = _vaultGeneration;
    if (!await ref.read(sourceRepositoryProvider).isVaultMedia(identity)) {
      return false;
    }
    _sensitive = true;
    await _vaultChannelReady.future.timeout(const Duration(seconds: 5));
    try {
      final allowed =
          await WindowController.fromWindowId(
                widget.arguments['mainWindowId'] as String,
              )
              .invokeMethod('authorizeVaultPlayback', {
                'sourceId': identity.sourceId,
                'localId': identity.localId,
              })
              .timeout(const Duration(seconds: 3));
      if (allowed == true && generation == _vaultGeneration) return true;
    } catch (_) {
      // Private opens require an active authorization from the main window.
    }
    throw vaultLockedFailure;
  }

  Future<void> _hidePrivatePlayback() async {
    _session.pausePrivatePlayback();
    unawaited(windowManager.hide().catchError((Object _) {}));
    await _destroy(privacy: true);
  }

  Future<void> _present() async {
    if (Platform.isMacOS) {
      await const MethodChannel('reelnest/player_window')
          .invokeMethod<void>('present');
    } else {
      await widget.window.show();
      if (!_destroyed) await windowManager.focus();
    }
  }

  Future<void> _configure() async {
    await windowManager.setPreventClose(true);
    if (_destroyed) return;
    await windowManager.setTitleBarStyle(
      TitleBarStyle.hidden,
      windowButtonVisibility: hasNativePlayerWindowButtons,
    );
    await widget.window.setWindowMethodHandler((call) async {
      if (call.method == 'play') {
        if (_destroyed || (_page.currentState?.closing ?? false)) {
          throw PlatformException(
            code: 'player_closing',
            message: '播放器正在关闭，请稍后重试。',
          );
        }
        // A reused hidden/minimized window must render the surface commit
        // before open() can start playback and return to the caller.
        await _present();
        if (_destroyed) throw vaultLockedFailure;
        final id = _identity(Map<String, dynamic>.from(call.arguments as Map));
        final rawTarget = (call.arguments as Map)['transient'];
        if (rawTarget is Map) {
          _sensitive = true;
          await _session.openTransient(
            TransientPlaybackTarget.fromJson(
              Map<String, dynamic>.from(rawTarget),
            ),
          );
          if (!_session.lastOpenSucceeded) {
            throw PlatformException(
              code: 'playback_open_failed',
              message:
                  _session.transitionMessage ?? _session.error ?? '视频未能打开。',
            );
          }
          return null;
        }
        final version = (call.arguments as Map)['mediaVersion'] as String?;
        if (_session.item?.identity != id ||
            _session.mediaVersion != version ||
            _session.error != null) {
          final previousRefresh = _identityRefresh;
          await _session.openResource(id, version);
          // A successful switch already notified the main window through the
          // session listener. Failed opens and same-item retries may not do so.
          final refresh = _identityRefresh;
          if (refresh == null || identical(refresh, previousRefresh)) {
            await _notifyMain();
          } else {
            await refresh;
          }
          if (!_session.lastOpenSucceeded ||
              _session.item?.identity != id ||
              _session.mediaVersion != version ||
              _session.error != null) {
            throw PlatformException(
              code: 'playback_open_failed',
              message:
                  _session.transitionMessage ??
                  _session.saveError ??
                  _session.error ??
                  '视频未能打开。',
            );
          }
        }
        return null;
      }
      if (call.method == 'vaultLocked') {
        _vaultGeneration++;
        final identity = _session.item?.identity;
        if (_session.hasPrivateMedia ||
            (identity != null &&
                !isTransientPlayback(identity) &&
                await ref
                    .read(sourceRepositoryProvider)
                    .isVaultMedia(identity))) {
          unawaited(_hidePrivatePlayback().catchError((Object _) {}));
        }
        return null;
      }
      if (call.method == 'close') {
        _forceClose |= call.arguments != 'allowReuse';
        await _requestClose();
        if (!_destroyed) _forceClose = false;
        return _destroyed;
      }
      if (call.method == 'playbackMarkersChanged') {
        final ids = List<String>.from(
          (call.arguments as Map)['sourceIds'] as List,
        );
        if (!_destroyed && ids.contains(_session.item?.identity.sourceId)) {
          await _session.refreshTimeline();
        }
        return null;
      }
      // Memory lifecycle runs use the real player window and native window
      // manager, while keeping this probe out of normal builds.
      if (const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE') &&
          call.method == 'memoryFullscreen') {
        if (_destroyed) return false;
        await windowManager.setFullScreen(call.arguments == true);
        return await windowManager.isFullScreen();
      }
      if (const bool.fromEnvironment('REELNEST_SOAK') &&
          const bool.fromEnvironment('REELNEST_ENGINE_PROBE') &&
          call.method == 'probePlaying') {
        if (_destroyed || call.arguments is! bool) return false;
        if (_session.clock.playing != call.arguments) await _session.toggle();
        return true;
      }
      if (call.method == 'status') {
        return {
          'closing': _destroyed || (_page.currentState?.closing ?? false),
          'starting': Platform.isMacOS && _page.currentState == null,
          'loading': _session.loading || !_surfaceReady,
          'error': _session.error,
          'positionMs': _session.clock.position.inMilliseconds,
          'durationMs': _session.clock.duration.inMilliseconds,
          'playing': _session.clock.playing,
          if (const bool.fromEnvironment('REELNEST_SOAK')) ...{
            'engineMs': _session.engine?.clock.position.inMilliseconds,
            'updates': _soakUpdates,
            'bufferStarts': _soakBufferStarts,
            'fullscreen': await windowManager.isFullScreen(),
            'focused': await windowManager.isFocused(),
            'buffering': _session.clock.buffering,
            'volume': _session.clock.volume,
          },
        };
      }
      throw MissingPluginException('Unknown player window method');
    });
    _vaultChannelReady.complete();
    if (_destroyed) return;
    await windowManager.setTitle('ReelNest');
    var preferredWidth = PlayerWindowCoordinator.defaultPreferredWidth;
    try {
      preferredWidth = await _session.preferences.number(
        'videoPlayerPreferredWidth',
        PlayerWindowCoordinator.defaultPreferredWidth,
      );
    } catch (_) {
      // Opening playback must not depend on a non-essential preference read.
    }
    if (_destroyed) return;
    await _windowCoordinator.configureNormalWindow(
      aspect: 16 / 9,
      preferredWidth: preferredWidth,
    );
    _windowConfigured = true;
    if (_destroyed) return;
    await _present();
    if (_destroyed) return;
    _syncWindowGeometry();
  }

  @override
  void onWindowResize() {
    _rememberWindowTimer?.cancel();
    _rememberWindowTimer = Timer(
      const Duration(milliseconds: 420),
      () => unawaited(_rememberWindowWidth()),
    );
  }

  Future<void> _rememberWindowWidth() async {
    if (!_windowConfigured ||
        _destroyed ||
        _windowCoordinator.miniMode ||
        _windowCoordinator.busy ||
        _windowCoordinator.applyingNormalBounds ||
        await windowManager.isFullScreen() ||
        await windowManager.isMaximized()) {
      return;
    }
    final width = (await windowManager.getBounds()).width;
    if (!width.isFinite ||
        width < PlayerWindowCoordinator.normalMinimumSize.width) {
      return;
    }
    _windowCoordinator.rememberPreferredWidth(width);
    try {
      await _session.preferences.rememberNumber(
        'videoPlayerPreferredWidth',
        width,
      );
    } catch (_) {
      // The current window remains usable even if preference persistence fails.
    }
  }

  @override
  void onWindowEnterFullScreen() => _page.currentState?.updateFullscreen(true);

  @override
  void onWindowLeaveFullScreen() => _page.currentState?.updateFullscreen(false);

  @override
  void onWindowMaximize() => _page.currentState?.updateMaximized(true);

  @override
  void onWindowUnmaximize() => _page.currentState?.updateMaximized(false);

  Future<void> _notifyMain() async {
    if (_playedSourceIds.isEmpty) return;
    // Include previous sources when reusing the player across libraries.
    await _sendToMain('playbackChanged', {
      'sourceIds': _playedSourceIds.toList(),
    });
  }

  Future<void> _sendToMain(String method, Object arguments) async {
    try {
      await WindowController.fromWindowId(
        widget.arguments['mainWindowId'] as String,
      ).invokeMethod(method, arguments).timeout(const Duration(seconds: 3));
    } catch (_) {
      /* Main may already be closing. Progress is on disk. */
    }
  }

  Future<void> _destroy({bool privacy = false}) async {
    if (_destroyed) return;
    _destroyed = true;
    _rememberWindowTimer?.cancel();
    await _session.close();
    if (privacy && _session.saveError != null) {
      await _session.close(discardProgress: true);
    }
    await _notifyMain();
    // The policy stream belongs to this window's connection scope. Cancel it
    // before closing repositories so a late policy event cannot retain the
    // session, window state or connection while the native child is draining.
    if (!_policyCancelled) {
      _policyCancelled = true;
      await _policyChanges.cancel();
    }
    // Finish this engine's cache work while its database and plugins still live.
    // ProviderScope disposal does not await asynchronous onDispose callbacks.
    await ref.read(embyCacheProvider).dispose();
    ref.read(embyConnectionProvider).dispose();
    await ref.read(sourceRepositoryProvider).close();
    await _diagnostics.close();
    // window_manager.destroy posts WM_QUIT on Windows, which would exit
    // every engine. Close this native window after committing the checkpoint.
    windowManager.removeListener(this);
    _session.removeListener(_onPlaybackChanged);
    _session.timeline.removeListener(_onTimelineChanged);
    final park = widget.onIdle;
    if (park != null &&
        !privacy &&
        !_forceClose &&
        !_sensitive &&
        _windowConfigured &&
        !_windowCoordinator.busy &&
        !_windowCoordinator.miniMode) {
      try {
        await _windowGeometry;
        if (!await windowManager.isFullScreen() &&
            !await windowManager.isMaximized() &&
            !await windowManager.isMinimized()) {
          await windowManager.setAlwaysOnTop(false);
          await park();
          return;
        }
      } on Exception {
        // Fall back to native close if the window cannot be parked.
      }
    }
    await windowManager.setPreventClose(false);
    // Only the committed, non-reusable child reaches here. Remove the
    // closure that owns this State while the messenger is still attached.
    if (Platform.isMacOS && _vaultChannelReady.isCompleted) {
      await _unregisterWindowHandler(widget.window);
    }
    await _closeCommittedWindow();
    // The macOS engine remains alive for mpv's delayed destroy. Unmount
    // the session and ProviderScope without waiting for a hidden vsync.
    if (Platform.isMacOS && mounted) runApp(const SizedBox.shrink());
  }

  Future<void> _requestClose() {
    final page = _page.currentState;
    if (page != null) return page.requestClose();
    // No session has opened yet. Never park an uninitialized host.
    _forceClose = true;
    return _destroy();
  }

  @override
  void onWindowClose() {
    if (!_destroyed) {
      unawaited(_requestClose());
    }
  }

  @override
  void dispose() {
    _rememberWindowTimer?.cancel();
    windowManager.removeListener(this);
    _session.removeListener(_onPlaybackChanged);
    _session.timeline.removeListener(_onTimelineChanged);
    if (!_policyCancelled) {
      _policyCancelled = true;
      unawaited(_policyChanges.cancel());
    }
    _windowCoordinator.dispose();
    _session.dispose();
    unawaited(_diagnostics.close());
    super.dispose();
  }

  // The first plain frame and the video frame share one theme per window.
  final _theme = ThemeData.dark(useMaterial3: true);

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _theme,
    home: !_surfaceReady ? const ColoredBox(color: Colors.black) : _player(),
  );

  Widget _player() => TransientMediaDropTarget(
    openFile: ref.read(transientPlaybackLauncherProvider).openFile,
    onError: (error) {
      _session.transitionMessage = error is SourceFailure
          ? error.message
          : '视频未能打开，请检查文件或重试。';
      if (mounted) setState(() {});
    },
    child: VideoPlayerPage(
      key: _page,
      identity: _initial,
      initialTransient: _initialTransient,
      initialVersion: widget.arguments['mediaVersion'] as String?,
      session: _session,
      closeWindow: _destroy,
      setFullscreen: windowManager.setFullScreen,
      windowCoordinator: _windowCoordinator,
      openExternal: () async {
        final launcher = ref.read(externalPlaybackServiceProvider);
        final target = _session.transientTarget;
        if (target != null) {
          await launcher.openTransient(target);
        } else if (_session.mediaVersion case final version?) {
          await launchVersion(
            launcher,
            _session.item?.identity ?? _initial,
            version,
          );
        } else if (_session.item != null) {
          await launcher.openLibrary(_session.item!.identity);
        } else {
          await launcher.openLibrary(_initial);
        }
      },
    ),
  );
}

// Both parked and live windows own an IPC handler. Keep it through reuse,
// then remove it before the native messenger starts shutting down.
Future<void> _unregisterWindowHandler(WindowController window) async {
  try {
    await window.setWindowMethodHandler(null);
  } on MissingPluginException {
    // The native window was already removed.
  } on WindowChannelException {
    // A concurrent unregister must not prevent the committed close.
  } on PlatformException {
    // The plugin may already have detached.
  }
}

Future<void> _closeCommittedWindow() async {
  if (Platform.isMacOS) {
    try {
      await const MethodChannel('reelnest/player_window')
          .invokeMethod<void>('closeCommitted');
      return;
    } on MissingPluginException {
      // Older runners only expose window_manager.
    }
  }
  await windowManager.close();
}
