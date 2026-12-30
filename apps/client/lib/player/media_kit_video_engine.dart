import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:media_kit/media_kit.dart' hide VideoTrack;
import 'package:media_kit_video/media_kit_video.dart';
// Pinned to media_kit_video 2.0.1. See _useWindowSize.
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/native_video_controller/native_video_controller.dart'
    show NativeVideoController;
import 'package:path/path.dart' as p;

import 'coalesced_refresh.dart';
import 'mpv_screenshot.dart';
import 'video_screenshot_engine.dart';
import '../features/playback/domain/video_screenshot.dart';
import 'video_engine.dart';
import 'video_viewport.dart';
import 'video_tracks.dart';
import 'video_track_shortcut_engine.dart';
import 'video_timeline.dart';
import 'playback_diagnostics.dart';
import 'video_load_monitor.dart';
import 'video_network_speed.dart';
import 'video_subtitle_settings_engine.dart';
import 'video_playback_stats.dart';
import 'mpv_playback_stats_reader.dart';
import 'video_display_settings_engine.dart';
import 'video_color_adjustments_engine.dart';
import 'software_video_colors.dart';
import 'software_video_render_settings.dart';
import 'video_sharpen_engine.dart';
import 'video_denoise_engine.dart';
import 'video_equalizer_engine.dart';
import '../features/playback/domain/video_equalizer_settings.dart';
import 'video_performance_settings_engine.dart';
import 'video_render_settings_engine.dart';
import '../features/playback/domain/video_render_settings.dart';
import '../features/playback/domain/video_performance_settings.dart';
import 'mpv_owned_video_filters.dart';
import '../features/playback/domain/video_sharpen_mode.dart';
import '../features/playback/domain/video_denoise_mode.dart';
import 'mpv_node_property.dart';
import '../features/playback/domain/video_display_settings.dart';
import '../features/playback/domain/video_color_adjustments.dart';
import '../features/playback/domain/video_subtitle_settings.dart';
import '../platform/playback_sleep_guard.dart';

class MediaKitVideoEngine
    implements
        VideoEngine,
        VideoTrackShortcutEngine,
        VideoTimelineEngine,
        VideoAspectEngine,
        VideoSubtitleSettingsEngine,
        VideoStatsEngine,
        VideoDisplayEngine,
        VideoColorEngine,
        VideoSharpenEngine,
        VideoDenoiseEngine,
        VideoEqualizerEngine,
        VideoPerformanceEngine,
        VideoRenderEngine,
        VideoScreenshotEngine,
        DiagnosableVideoEngine {
  factory MediaKitVideoEngine.forWindow(Size physicalSize) {
    final size = Platform.isMacOS
        ? VideoViewport.pixels(physicalSize, 1)
        : null;
    if (size == null) return MediaKitVideoEngine();
    final engine = MediaKitVideoEngine(
      videoConfiguration: VideoControllerConfiguration(
        width: size.$1,
        height: size.$2,
      ),
    );
    engine._video.notifier.addListener(engine._useWindowSize);
    return engine;
  }

  bool _windowSized = false;

  // In 2.0.1 even a fixed output is overwritten by the plugin's source-size
  // subscription. The notifier fires synchronously before open is unblocked.
  // Only the dedicated macOS window owns sizing from creation to disposal.
  // Keep our own videoParams listener for aspect, rotation and clock updates.
  void _useWindowSize() {
    final controller = _video.notifier.value;
    if (_disposed || controller is! NativeVideoController) return;
    final subscription = controller.videoParamsSubscription;
    if (subscription == null) return;
    _windowSized = true;
    controller.videoParamsSubscription = null;
    unawaited(subscription.cancel());
  }

  MediaKitVideoEngine({
    Player? player,
    VideoControllerConfiguration videoConfiguration =
        const VideoControllerConfiguration(),
  }) {
    MediaKit.ensureInitialized();
    _player =
        player ??
        Player(
          configuration: const PlayerConfiguration(
            title: 'ReelNest',
            libass: true,
            logLevel: MPVLogLevel.warn,
          ),
        );
    _video = VideoController(_player, configuration: videoConfiguration);
    // media_kit_video attaches its controller in a post-frame callback.
    // Switching on an already idle page may have no pending frame.
    WidgetsBinding.instance.ensureVisualUpdate();
    _sleep = PlaybackSleepGuard((warning) {
      if (!_disposed) {
        _warning = warning;
        _emitClock();
      }
    });
    void publish(dynamic _) => _emitClock();
    _subscriptions.addAll([
      _player.stream.position.listen(publish),
      _player.stream.duration.listen((value) {
        if (_networkResource && value > Duration.zero) {
          _loadMonitor?.parametersAvailable();
        }
        publish(value);
      }),
      _player.stream.playing.listen(publish),
      _player.stream.buffering.listen(publish),
      _player.stream.completed.listen(publish),
      _player.stream.volume.listen(publish),
      _player.stream.rate.listen(publish),
      _player.stream.videoParams.listen((params) {
        if (_networkResource && (params.dw ?? 0) > 0 && (params.dh ?? 0) > 0) {
          _loadMonitor?.parametersAvailable();
        }
        if (!_windowSized) {
          _viewport.source(params.dw, params.dh, params.rotate);
        }
        _emitClock(geometryChanged: true);
      }),
      _player.stream.tracks.listen((_) => _scheduleRefresh()),
      _player.stream.track.listen((_) => _scheduleRefresh()),
      _player.stream.audioDevices.listen((_) => _publishDevices()),
      _player.stream.audioDevice.listen((_) => _publishDevices()),
      _player.stream.error.listen((error) {
        // libmpv reports a rejected external subtitle through the same log
        // stream as decoder failures. addSubtitle verifies its new track and
        // reports that rejection separately; the playing video stays valid.
        if (error.startsWith('Can not open external file ')) return;
        _backendIssue = PlaybackIssue.prefer(
          _backendIssue,
          PlaybackIssue.backend(error),
        );
        diagnosticTrace?.event(
          'backend_error',
          code: _backendIssue!.code,
          status: _backendIssue!.status,
        );
        if (!_opening) _scheduleFailureCheck();
      }),
      _player.stream.log.listen((entry) {
        if (entry.level != 'error' &&
            entry.level != 'warn' &&
            entry.level != 'fatal') {
          return;
        }
        final issue = PlaybackIssue.backend(entry.text);
        if (!entry.text.startsWith('Can not open external file ') &&
            issue.isStreamFailure) {
          _backendIssue = PlaybackIssue.prefer(_backendIssue, issue);
          if (!_opening) _scheduleFailureCheck();
        }
        // Prefixes and messages can contain paths; keep only classified codes.
        diagnosticTrace?.event(
          'backend_${entry.level == 'warn' ? 'warning' : 'detail'}',
          code: issue.code,
          status: issue.status,
        );
      }),
    ]);
  }
  late final Player _player;
  late final VideoController _video;
  late final PlaybackSleepGuard _sleep;
  VideoClock? _lastPublished;
  String? _warning;
  late final _changes = StreamController<VideoClock>.broadcast(
    onCancel: () {
      _lastPublished = null;
    },
  );
  final _subscriptions = <StreamSubscription<dynamic>>[];
  String? _error;
  @override
  PlaybackTrace? diagnosticTrace;
  PlaybackIssue? _backendIssue;
  bool _opening = false;
  VideoLoadMonitor? _loadMonitor;
  Timer? _failureCheck;
  bool _disposed = false;
  int _statsGeneration = 0;
  bool _networkResource = false;
  bool _requestedPlayback = false;
  bool _observingNetworkSpeed = false;
  int? _networkBytesPerSecond;
  late final _viewport = VideoViewport(_video.setSize, (error, stack) {
    diagnosticTrace?.failure('video_viewport_resize_failed', error, stack);
    if (!_disposed) {
      _warning = '画面显示区域更新失败，请调整窗口大小或重新打开视频。';
      _emitClock();
    }
  }, fastStart: Platform.isMacOS);
  final _screenshotSurface = GlobalKey();
  Future<void> _captures = Future.value();

  @override
  Future<Uint8List> captureCurrentFrame(VideoScreenshotMode mode) {
    final capture = _captures.then((_) async {
      _checkAlive();
      if (_opening ||
          _error != null ||
          (_player.state.width ?? 0) <= 0 ||
          (_player.state.height ?? 0) <= 0) {
        throw const VideoScreenshotFailure('当前画面暂不可截图，请稍后重试。');
      }
      ui.Image? image;
      try {
        if (mode == VideoScreenshotMode.window) {
          // Original renderView capture: video viewport, subtitles and borders;
          // no Flutter player controls, menu, HUD or another desktop window.
          await WidgetsBinding.instance.endOfFrame.timeout(
            const Duration(seconds: 2),
          );
          _checkAlive();
          final context = _screenshotSurface.currentContext;
          final boundary = context?.findRenderObject();
          if (context == null ||
              !context.mounted ||
              boundary is! RenderRepaintBoundary ||
              !boundary.attached ||
              boundary.size.isEmpty) {
            throw const VideoScreenshotFailure('视频画面尚未显示，无法保存窗口所见。');
          }
          final ratio = View.of(context).devicePixelRatio;
          VideoScreenshotLimits.dimensions(
            (boundary.size.width * ratio).ceil(),
            (boundary.size.height * ratio).ceil(),
          );
          image = await boundary.toImage(pixelRatio: ratio);
        } else {
          final raw = await captureMpvScreenshot(_native, mode);
          _checkAlive();
          final decoded = Completer<ui.Image>();
          ui.decodeImageFromPixels(
            raw.bgra,
            raw.width,
            raw.height,
            ui.PixelFormat.bgra8888,
            decoded.complete,
            rowBytes: raw.stride,
          );
          image = await decoded.future;
        }
        _checkAlive();
        final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
        _checkAlive();
        if (encoded == null) throw const VideoScreenshotFailure('无法编码截图，请重试。');
        final png = encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        );
        VideoScreenshotLimits.png(png);
        return png;
      } finally {
        image?.dispose();
      }
    });
    _captures = capture.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return capture;
  }

  void _checkAlive() {
    if (_disposed) throw const PlaybackIssue('cancelled');
  }

  void _scheduleFailureCheck() {
    _failureCheck?.cancel();
    _failureCheck = Timer(const Duration(milliseconds: 150), () async {
      try {
        final idle = await _native.getProperty('idle-active');
        if (_disposed || _opening || _player.state.completed || idle != 'yes') {
          return;
        }
        final issue = _backendIssue;
        if (issue == null) return;
        _error = issue.message;
        diagnosticTrace?.event(
          'playback_terminal_error',
          code: issue.code,
          status: issue.status,
        );
        _emitClock();
      } catch (error, stack) {
        diagnosticTrace?.failure('failure_probe_failed', error, stack);
      }
    });
  }

  Future<VideoLoadSnapshot> _loadSnapshot(VideoLoadMonitor monitor) =>
      readVideoLoadSnapshot(
        property: _native.getProperty,
        duration: () => _player.state.duration,
        checkAlive: () {
          _checkAlive();
          if (monitor.cancelled || monitor.timedOutAt != null) {
            throw const PlaybackIssue('cancelled');
          }
        },
      );

  @override
  double? get videoAspectRatio {
    final params = _player.state.videoParams;
    final aspect = params.aspect;
    if (aspect != null && aspect.isFinite && aspect > 0) {
      return (params.rotate ?? 0) % 180 == 90 ? 1 / aspect : aspect;
    }
    final width = params.dw ?? _player.state.width;
    final height = params.dh ?? _player.state.height;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return (params.rotate ?? 0) % 180 == 90 ? height / width : width / height;
  }

  double _boost = 1;
  double _volume = 80;
  late final _trackRefresh = CoalescedRefresh(_readTracks);
  final _trackChanges = StreamController<VideoTrackState>.broadcast();
  VideoTrackState _tracks = const VideoTrackState();
  NativePlayer get _native => _player.platform as NativePlayer;

  @override
  VideoRenderSettings renderSettings = const VideoRenderSettings();
  late final _renderCommands = MpvRenderSettingsCommands(
    command: _native.command,
    read: _native.getProperty,
  );
  late final _softwareRender = MpvSoftwareRenderSettings(_ownedFilters);

  @override
  Future<void> setRenderSettings(VideoRenderSettings value) async {
    _checkAlive();
    await _native.waitForPlayerInitialization;
    await _native.waitForVideoControllerInitializationIfAttached;
    _checkAlive();
    final renderer = readMpvNodeProperty(
      _native,
      'user-data/reelnest/render-api',
    );
    if (renderer == 'sw') {
      await _setSoftwareRenderSettings(value);
      _checkAlive();
      renderSettings = value;
      return;
    }
    if (renderer != 'opengl') {
      throw StateError('Video renderer is not initialized');
    }
    try {
      await _renderCommands.apply(value);
    } catch (_) {
      try {
        renderSettings = await _renderCommands.current();
      } catch (_) {}
      rethrow;
    }
    _checkAlive();
    renderSettings = value;
  }

  Future<void> _setSoftwareRenderSettings(VideoRenderSettings value) async {
    final params = readMpvNodeProperty(_native, 'video-params');
    final before = await _ownedFilters.snapshot();
    try {
      final hasHdr = await _softwareRender.apply(value, params);
      final hadHdr = before.any(
        (filter) => filter.label == MpvSoftwareRenderSettings.toneLabel,
      );
      if (hadHdr != hasHdr && !colorAdjustments.isNeutral) {
        await _softwareColors.apply(colorAdjustments);
      }
    } catch (error, stack) {
      try {
        await _ownedFilters.restore(before);
      } catch (_) {
        throw const VideoRenderRollbackFailure();
      }
      if (error is VideoColorRollbackFailure) {
        throw const VideoRenderRollbackFailure();
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  @override
  VideoPerformanceSettings performanceSettings =
      const VideoPerformanceSettings();
  late final _performanceCommands = MpvPerformanceCommands(
    command: _native.command,
    read: _native.getProperty,
  );

  @override
  Future<void> setPerformanceSettings(VideoPerformanceSettings value) async {
    _checkAlive();
    // The controller sets its own initial hwdec. Wait for it before applying
    // saved settings, otherwise it can overwrite the user's mode before open.
    await _native.waitForPlayerInitialization;
    await _native.waitForVideoControllerInitializationIfAttached;
    _checkAlive();
    try {
      await _performanceCommands.apply(value);
    } catch (_) {
      try {
        performanceSettings = await _performanceCommands.current();
      } catch (_) {
        // A partially restored profile has no valid boolean representation;
        // the rollback-specific warning requires the user to reapply it.
      }
      rethrow;
    }
    _checkAlive();
    performanceSettings = value;
  }

  late final _subtitleCommands = MpvSubtitleSettingsCommands(
    command: _native.command,
    read: _native.getProperty,
  );
  late final _displayCommands = MpvDisplaySettingsCommands(
    command: _native.command,
    read: (name) async {
      if (name != 'vf') return _native.getProperty(name);
      await _native.waitForPlayerInitialization;
      await _native.waitForVideoControllerInitializationIfAttached;
      final node = readMpvNodeProperty(_native, 'vf');
      if (node is! List) throw StateError('Video filters unavailable');
      return jsonEncode(node);
    },
  );
  @override
  VideoDisplaySettings displaySettings = const VideoDisplaySettings();
  @override
  Future<void> setDisplaySettings(VideoDisplaySettings value) async {
    _checkAlive();
    await _displayCommands.apply(value);
    _checkAlive();
    displaySettings = value;
  }

  @override
  VideoColorAdjustments colorAdjustments = VideoColorAdjustments.neutral;
  @override
  VideoSharpenMode sharpenMode = VideoSharpenMode.off;
  @override
  VideoEqualizerSettings equalizerSettings = const VideoEqualizerSettings();
  late final _equalizerCommands = MpvEqualizerCommands(
    command: _native.command,
    read: (name) async => jsonEncode(readMpvNodeProperty(_native, name)),
  );
  @override
  Future<void> setEqualizerSettings(VideoEqualizerSettings value) async {
    _checkAlive();
    try {
      await _equalizerCommands.apply(value);
    } on VideoEqualizerRollbackFailure {
      try {
        equalizerSettings = await _equalizerCommands.actual(equalizerSettings);
      } catch (_) {}
      rethrow;
    }
    _checkAlive();
    equalizerSettings = value;
  }

  late final _ownedFilters = MpvOwnedVideoFilters(
    command: _native.command,
    read: (name) async => jsonEncode(readMpvNodeProperty(_native, name)),
  );
  late final _sharpenCommands = MpvSharpenCommands(filters: _ownedFilters);
  @override
  Future<void> setSharpenMode(VideoSharpenMode mode) async {
    _checkAlive();
    final before = await _ownedFilters.snapshot();
    try {
      await _sharpenCommands.apply(mode);
      if (!colorAdjustments.isNeutral &&
          readMpvNodeProperty(_native, 'user-data/reelnest/render-api') ==
              'sw') {
        // Enabling/disabling unsharp may convert RGB <-> YUV upstream of the
        // CPU color stage. Rebuild that stage using the new effective matrix.
        await _softwareColors.apply(colorAdjustments);
      }
    } catch (error, stack) {
      var rollbackFailed = false;
      try {
        await _ownedFilters.restore(before);
      } catch (_) {
        rollbackFailed = true;
      }
      try {
        sharpenMode = await _sharpenCommands.current();
      } catch (_) {}
      if (rollbackFailed || error is VideoSharpenRollbackFailure) {
        throw const VideoSharpenRollbackFailure();
      }
      Error.throwWithStackTrace(error, stack);
    }
    _checkAlive();
    sharpenMode = mode;
  }

  @override
  VideoDenoiseMode denoiseMode = VideoDenoiseMode.off;
  late final _denoiseCommands = MpvDenoiseCommands(_ownedFilters);

  @override
  Future<void> setDenoiseMode(VideoDenoiseMode mode) async {
    _checkAlive();
    try {
      // atadenoise accepts both planar RGB and YUV, so it does not need to
      // force the matrix conversion used by the sharpening filter.
      await _denoiseCommands.apply(mode);
    } on VideoDenoiseRollbackFailure {
      try {
        denoiseMode = await _denoiseCommands.current();
      } catch (_) {}
      rethrow;
    }
    _checkAlive();
    denoiseMode = mode;
  }

  late final _colorCommands = MpvColorAdjustmentCommands(
    command: _native.command,
    read: _native.getProperty,
  );
  late final _softwareColors = MpvSoftwareColorCommands(
    command: _native.command,
    read: (name) async => name == 'vf'
        ? jsonEncode(readMpvNodeProperty(_native, name))
        : _native.getProperty(name),
  );
  @override
  Future<void> setColorAdjustments(VideoColorAdjustments value) async {
    _checkAlive();
    final next = value.normalized;
    try {
      final renderer = readMpvNodeProperty(
        _native,
        'user-data/reelnest/render-api',
      );
      if (renderer == 'sw') {
        await _softwareColors.apply(next);
      } else if (renderer == 'opengl' || next.isNeutral) {
        await _colorCommands.apply(next);
      } else {
        throw StateError('Video renderer is not initialized');
      }
    } catch (_) {
      // A failed rollback can leave only some native properties changed.
      // Reflect the readable state rather than asserting the old UI values.
      try {
        colorAdjustments = await _colorCommands.current();
      } catch (_) {}
      rethrow;
    }
    _checkAlive();
    colorAdjustments = next;
  }

  @override
  VideoSubtitleStyle subtitleStyle = VideoSubtitleStyle.standard;
  @override
  VideoTimingSettings timing = const VideoTimingSettings();
  late final _timelineCommands = MpvTimelineCommands(
    command: (args) => _native.command(args),
    read: (name) => _native.getProperty(name),
  );
  final _chapterChanges = StreamController<List<VideoChapter>>.broadcast();
  List<VideoChapter> _chapters = const [];
  String? _chapterSnapshot;
  bool _observingChapters = false;
  bool _observingIdle = false;
  @override
  List<VideoChapter> get chapters => _chapters;
  @override
  Stream<List<VideoChapter>> get chapterChanges => _chapterChanges.stream;
  @override
  Future<void> refreshChapters() async {
    if (_disposed) return;
    _acceptChapters(await _native.getProperty('chapter-list'));
  }

  void _acceptChapters(String raw) {
    if (_disposed || raw == _chapterSnapshot) return;
    final chapters = VideoChapter.decode(raw);
    _chapterSnapshot = raw;
    _chapters = chapters;
    _chapterChanges.add(chapters);
  }

  @override
  Future<void> setLoopCurrentItem(bool enabled) =>
      _timelineCommands.setLoopCurrentItem(enabled);
  @override
  Future<void> setABLoop(Duration? start, Duration? end) =>
      _timelineCommands.setABLoop(start, end);
  @override
  Future<void> stepFrame({required bool backward}) async {
    // mpv frame commands pause as well; explicitly use media_kit.pause so its
    // playing stream and the sleep guard also reflect this user action.
    await pause();
    await _timelineCommands.stepFrame(backward: backward);
  }

  @override
  VideoTrackState get tracks => _tracks;
  @override
  Stream<VideoTrackState> get trackChanges => _trackChanges.stream;
  Future<void>? _scheduledTrackRefresh;
  void _scheduleRefresh() {
    if (_disposed) return;
    final pending = refreshTracks();
    if (identical(_scheduledTrackRefresh, pending)) return;
    _scheduledTrackRefresh = pending;
    void clear() {
      if (identical(_scheduledTrackRefresh, pending)) {
        _scheduledTrackRefresh = null;
      }
    }

    unawaited(
      pending.then<void>(
        (_) => clear(),
        onError: (Object error, StackTrace stack) {
          clear();
          diagnosticTrace?.failure('track_refresh_failed', error, stack);
        },
      ),
    );
  }

  @override
  Future<void> refreshTracks() => _trackRefresh.request();

  Future<void> _readTracks() async {
    if (_disposed) return;
    final raw = await _native.getProperty('track-list');
    final list = raw.isEmpty ? <dynamic>[] : jsonDecode(raw) as List;
    final available = list
        .whereType<Map>()
        .where((t) => t['type'] == 'audio' || t['type'] == 'sub')
        .map((t) => VideoTrack.fromMpv(Map<String, dynamic>.from(t)))
        .toList();
    final audioId = int.tryParse(await _native.getProperty('aid'));
    final subtitleId = int.tryParse(await _native.getProperty('sid'));
    final secondaryId = int.tryParse(
      await _native.getProperty('secondary-sid'),
    );
    final auto = await _native.getProperty('sub-auto');
    final delay = double.tryParse(await _native.getProperty('sub-delay')) ?? 0;
    if (_disposed) return;
    _tracks = VideoTrackState(
      audio: available.where((t) => t.type == 'audio').toList(growable: false),
      subtitles: available
          .where((t) => t.type == 'sub')
          .toList(growable: false),
      audioId: audioId,
      subtitleId: subtitleId,
      secondarySubtitleId: secondaryId,
      autoSubtitles: auto != 'no' && auto.isNotEmpty,
      subtitleDelay: delay,
      volumeBoost: _boost,
    );
    _publishDevices(force: true);
  }

  // Device events already contain their state. Only track events need mpv reads.
  void _publishDevices({bool force = false}) {
    if (_disposed) return;
    final state = _player.state;
    final next = _tracks.withDevices(
      state.audioDevices
          .map((d) => VideoAudioDevice(d.name, d.description))
          .toList(growable: false),
      state.audioDevice.name,
    );
    if (!force && identical(next, _tracks)) return;
    _tracks = next;
    _trackChanges.add(next);
  }

  Future<void> _set(String property, String value) =>
      _native.command(['set', property, value]);
  Future<void> _select(String property, int? id, String fallback) async {
    await _set(property, id?.toString() ?? fallback);
    if (id != null && int.tryParse(await _native.getProperty(property)) != id) {
      throw StateError('Track selection rejected');
    }
  }

  @override
  Future<void> selectAudio(int? id) async {
    await _select('aid', id, 'auto');
    await refreshTracks();
  }

  @override
  Future<void> selectSubtitle(int? id) async {
    if (id != null && id == tracks.secondarySubtitleId) {
      await _set('secondary-sid', 'no');
    }
    await _select('sid', id, 'no');
    await _set('sub-visibility', id == null ? 'no' : 'yes');
    await refreshTracks();
  }

  @override
  Future<void> selectSecondarySubtitle(int? id) async {
    await _select('secondary-sid', id, 'no');
    if (id != null) await _set('secondary-sub-visibility', 'yes');
    await refreshTracks();
  }

  @override
  Future<void> enableAutoSubtitles() async {
    await _set('sub-auto', 'fuzzy');
    await _native.command(['rescan-external-files']);
    await _set('sub-visibility', 'yes');
    await refreshTracks();
  }

  @override
  Future<void> addSubtitle(String path) async {
    if (!await File(path).exists()) {
      throw StateError('Subtitle file unavailable');
    }
    final existing = tracks.subtitles
        .where(
          (t) =>
              t.externalFilename != null && p.equals(t.externalFilename!, path),
        )
        .firstOrNull;
    if (existing == null) {
      await _native.command(['sub-add', path, 'select']);
    } else {
      // Online downloads can atomically replace an auto-loaded sidecar. mpv
      // keeps its decoded text in memory until explicitly reloaded.
      await _native.command(['sub-reload', '${existing.id}']);
      await selectSubtitle(existing.id);
    }
    await _set('sub-visibility', 'yes');
    await refreshTracks();
    if (!tracks.subtitles.any(
      (t) =>
          t.external &&
          t.id == tracks.subtitleId &&
          t.externalFilename != null &&
          p.equals(t.externalFilename!, path),
    )) {
      throw StateError('Subtitle load rejected');
    }
  }

  @override
  Future<void> toggleSubtitleVisibility() async {
    await _native.command(['cycle', 'sub-visibility']);
    await refreshTracks();
  }

  @override
  Future<void> cycleSubtitleTrack() async {
    await _set('sub-visibility', 'yes');
    await _native.command(['cycle', 'sub']);
    await refreshTracks();
  }

  @override
  Future<void> cycleAudioTrack() async {
    await _native.command(['cycle', 'audio']);
    await refreshTracks();
  }

  @override
  Future<void> setSubtitleDelay(double seconds) async {
    final value = VideoTimingSettings.syncDelay(seconds);
    await _subtitleCommands.apply({'sub-delay': value});
    timing = timing.copyWith(subtitleDelay: value);
    await refreshTracks();
  }

  @override
  Future<void> setSubtitleStyle(VideoSubtitleStyle value) async {
    await _subtitleCommands.applyStyle(value);
    subtitleStyle = value.normalized;
  }

  @override
  Future<void> setAudioDelay(double seconds) async {
    final value = VideoTimingSettings.syncDelay(seconds);
    await _subtitleCommands.apply({'audio-delay': value});
    timing = timing.copyWith(audioDelay: value);
  }

  @override
  Future<void> setSubtitleScale(double scale) async {
    final value = VideoTimingSettings.scale(scale);
    await _subtitleCommands.apply({'sub-scale': value});
    timing = timing.copyWith(subtitleScale: value);
  }

  @override
  Future<void> setSubtitlePosition(double position) async {
    final value = VideoTimingSettings.position(position);
    await _subtitleCommands.apply({'sub-pos': value});
    timing = timing.copyWith(subtitlePosition: value);
  }

  @override
  Future<void> setVolumeBoost(double boost) async {
    final volume = clock.volume;
    _boost = boost.clamp(1, 2);
    await setVolume(volume);
    await refreshTracks();
  }

  @override
  Future<void> setAudioDevice(String name) async {
    await _set('audio-device', name);
    if (await _native.getProperty('audio-device') != name) {
      throw StateError('Audio device selection rejected');
    }
    await refreshTracks();
  }

  // mpv can signal several properties for an already updated player state.
  // Drop consecutive identical snapshots, never throttle real transitions.
  void _emitClock({bool geometryChanged = false}) {
    if (_disposed) return;
    final value = clock;
    _sleep.update(value.playing && !_player.state.completed && _error == null);
    if (!_changes.hasListener) {
      _lastPublished = null;
      return;
    }
    if (!geometryChanged && _lastPublished?.sameSnapshot(value) == true) return;
    _lastPublished = value;
    _changes.add(value);
  }

  @override
  VideoClock get clock {
    final state = _player.state;
    // With keep-open, mpv may signal EOF instead of idle after exhausting
    // HTTP retries. Classify it before any stream publishes a completed clock.
    final interrupted =
        _networkResource &&
        state.completed &&
        _backendIssue?.isPrematureEnd(state.position, state.duration) == true;
    final failure = _error ?? (interrupted ? _backendIssue?.message : null);
    return VideoClock(
      position: state.position,
      duration: state.duration,
      playing: state.playing,
      buffering: state.buffering,
      completed: state.completed && !interrupted,
      volume: _volume,
      rate: state.rate,
      error: failure,
      playingBeforeError: failure == null ? null : _requestedPlayback,
      warning: _warning,
      networkBytesPerSecond: _networkResource ? _networkBytesPerSecond : null,
    );
  }

  @override
  Stream<VideoClock> get changes => _changes.stream;
  @override
  Future<VideoPlaybackStats> readPlaybackStats() async {
    if (_disposed || _opening || _error != null) {
      return const VideoPlaybackStats();
    }
    final generation = _statsGeneration;
    final snapshot = await readMpvPlaybackStats(_native);
    return _disposed || _opening || generation != _statsGeneration
        ? const VideoPlaybackStats()
        : snapshot;
  }

  @override
  Future<void> open(String path, Duration start) async {
    _checkAlive();
    ++_statsGeneration;
    _lastPublished = null;
    _error = null;
    _requestedPlayback = false;
    _networkResource = ['http', 'https'].contains(Uri.tryParse(path)?.scheme);
    _networkBytesPerSecond = null;
    _backendIssue = null;
    _opening = true;
    final monitor = _loadMonitor = VideoLoadMonitor();
    try {
      diagnosticTrace?.stage('engine_configuration');
      if (_networkResource && !_observingNetworkSpeed) {
        try {
          await _native.observeProperty('cache-speed', (raw) async {
            if (_disposed || !_networkResource) return;
            final rate = parseVideoNetworkSpeed(raw);
            if (_networkBytesPerSecond == rate) return;
            _networkBytesPerSecond = rate;
            _emitClock();
          });
          _observingNetworkSpeed = true;
        } catch (error, stack) {
          diagnosticTrace?.failure('network_speed_unavailable', error, stack);
        }
      }
      _checkAlive();
      if (!_observingIdle) {
        await _native.observeProperty('idle-active', (_) async {
          if (!_disposed && !_opening && _backendIssue != null) {
            _scheduleFailureCheck();
          }
        });
        _observingIdle = true;
      }
      _checkAlive();
      await _set('sub-auto', 'fuzzy');
      _checkAlive();
      await _set('volume-max', '200');
      _checkAlive();
      await setVolume(80);
      _checkAlive();
      diagnosticTrace?.stage('engine_open');
      await _player.open(Media(path, start: start), play: false);
      _checkAlive();
      diagnosticTrace?.stage('engine_ready');
      await monitor.wait(
        read: () => _loadSnapshot(monitor),
        backendIssue: () => _backendIssue,
      );
      _checkAlive();
      // Readiness after decoder fallback makes earlier log errors non-terminal.
      if (_backendIssue != null) {
        diagnosticTrace?.event('backend_recovered', code: _backendIssue!.code);
      }
      _backendIssue = null;
      diagnosticTrace?.stage('engine_tracks');
      await refreshTracks();
      _checkAlive();
      try {
        if (!_observingChapters) {
          await _native.observeProperty('chapter-list', (raw) async {
            if (_disposed) return;
            try {
              _acceptChapters(raw);
            } catch (error, stack) {
              diagnosticTrace?.failure('chapter_refresh_failed', error, stack);
              /* Explicit refresh remains retryable. */
            }
          });
          _observingChapters = true;
        }
        await refreshChapters();
      } catch (error, stack) {
        diagnosticTrace?.failure('chapter_initialization_failed', error, stack);
        // An auxiliary chapter read must not block an otherwise valid video.
        // The session performs an explicit retry and exposes a control error.
      }
    } catch (error, stack) {
      if (monitor.timedOutAt case final phase?) {
        diagnosticTrace?.event(
          'engine_ready_timeout',
          code: phase.name,
          remote: _networkResource,
        );
      }
      diagnosticTrace?.failure('engine_open_failed', error, stack);
      rethrow;
    } finally {
      monitor.cancel();
      if (_loadMonitor == monitor) _loadMonitor = null;
      _opening = false;
      if (!_disposed && _backendIssue != null) {
        _scheduleFailureCheck();
      }
    }
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _requestedPlayback = false;
  }

  @override
  Future<void> play() async {
    await _player.play();
    _requestedPlayback = true;
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setRate(double rate) => _player.setRate(rate.clamp(.5, 3));
  @override
  Future<void> setPitchCorrection(bool enabled) =>
      _set('audio-pitch-correction', enabled ? 'yes' : 'no');
  @override
  Future<void> setVolume(double volume) async {
    final level = volume.clamp(0.0, 100.0);
    await _player.setVolume(level * _boost);
    // mpv's volume observation is asynchronous. Preserve the logical level
    // before the next boost command instead of reading the previous event.
    _volume = level;
    if (!_disposed) _emitClock();
  }

  @override
  Widget surface() => RepaintBoundary(
    key: _screenshotSurface,
    child: LayoutBuilder(
      builder: (context, constraints) {
        _viewport.layoutForView(context, constraints.biggest);
        return Video(
          controller: _video,
          controls: NoVideoControls,
          pauseUponEnteringBackgroundMode: !Platform.isMacOS,
          wakelock: false,
          fit: BoxFit.fill,
        );
      },
    ),
  );
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_statsGeneration;
    _loadMonitor?.cancel();
    _failureCheck?.cancel();
    _video.notifier.removeListener(_useWindowSize);
    final pendingViewport = _viewport.close();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _sleep.dispose();
    await _trackRefresh.close();
    await _captures;
    await pendingViewport;
    try {
      await _player.dispose();
    } finally {
      try {
        await _softwareRender.dispose();
      } catch (error, stack) {
        diagnosticTrace?.failure(
          'software_render_cleanup_failed',
          error,
          stack,
        );
      }
    }
    await _changes.close();
    await _trackChanges.close();
    await _chapterChanges.close();
  }
}
