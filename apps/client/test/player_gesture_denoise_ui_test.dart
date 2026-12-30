import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/domain/playback_options.dart';
import 'package:reelnest/features/playback/domain/video_denoise_mode.dart';
import 'package:reelnest/features/playback/domain/video_gesture_settings.dart';
import 'package:reelnest/features/playback/presentation/video_player_page.dart';
import 'package:reelnest/features/playback/presentation/player_window_coordinator.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/player/video_engine.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';

import 'support/fake_video_engine.dart';
import 'support/test_database.dart';

const _identity = (sourceId: 'fixture', localId: 'movie.mkv');
const _picture = Offset(400, 220);
const _windows = TargetPlatformVariant({TargetPlatform.windows});

void main() {
  Future<_PlayerSession> pumpPlayer(
    WidgetTester tester,
    List<bool> fullscreen, {
    double dpr = 1,
    Size size = const Size(800, 600),
    PlayerWindowCoordinator? windowCoordinator,
  }) async {
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // Create the session's serial queue and the fake decoder in the same
    // real-async zone used by addTearDown to close them.
    final session = (await tester.runAsync(() async {
      final sources = memorySources();
      return _PlayerSession(sources);
    }))!;
    addTearDown(() async {
      await session.close(discardProgress: true);
      session.dispose();
      await session.sources.close();
    });
    // Initialize the lazy playback progress in real time as well. Its initial
    // pending-write future must settle before real-time teardown awaits it.
    await tester.runAsync(() async => session.saveError);
    await tester.pumpWidget(
      MaterialApp(
        home: VideoPlayerPage(
          identity: _identity,
          session: session,
          closeWindow: () async {},
          setFullscreen: (value) async => fullscreen.add(value),
          windowCoordinator: windowCoordinator,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Future<void> doubleClick(WidgetTester tester) async {
    await tester.tapAt(_picture, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(_picture, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('picture wheel honors its switch and Windows DPI', (
    tester,
  ) async {
    final fullscreen = <bool>[];
    final session = await pumpPlayer(tester, fullscreen, dpr: 2);
    Future<void> wheel(Offset position, Offset delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: position, scrollDelta: delta),
      );
      await tester.pump();
    }

    await wheel(_picture, const Offset(0, -50));
    expect(session.volumeDeltas, isEmpty);
    session.setGestures(
      const VideoGestureSettings(mouseWheelVolumeEnabled: true),
    );
    await tester.pump();
    await wheel(_picture, const Offset(-50, 0));
    expect(session.volumeDeltas, isEmpty);
    await wheel(_picture, const Offset(0, -50));
    expect(session.volumeDeltas.single, closeTo(1.2, .001));
    expect(find.byKey(const ValueKey('player-volume-hud')), findsOneWidget);
    await wheel(_picture, const Offset(0, 50));
    expect(session.volumeDeltas.last, closeTo(-1.2, .001));

    final dock = find.byKey(const ValueKey('player-control-dock'));
    await wheel(tester.getCenter(dock), const Offset(0, -50));
    expect(session.volumeDeltas, hasLength(2));
    await tester.pump(const Duration(milliseconds: 960));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-volume-hud')), findsNothing);

    await doubleClick(tester);
    expect(fullscreen, [true]);
    session.setGestures(
      const VideoGestureSettings(doubleClickFullscreen: false),
    );
    await tester.pump();
    await doubleClick(tester);
    expect(fullscreen, [true]);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _windows);

  testWidgets('picture trackpad keeps seek, volume and pinch separate', (
    tester,
  ) async {
    final fullscreen = <bool>[];
    final session = await pumpPlayer(tester, fullscreen);
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );

    await trackpad.panZoomStart(_picture);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(7, 0));
    expect(session.seekDeltas, isEmpty);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(14, 0));
    await trackpad.panZoomEnd();
    expect(session.seekDeltas, [const Duration(milliseconds: -770)]);

    await trackpad.panZoomStart(_picture);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(-300, 0));
    await trackpad.panZoomEnd();
    expect(session.seekDeltas.last, const Duration(seconds: 8));
    expect(session.volumeDeltas, isEmpty);

    await trackpad.panZoomStart(_picture);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(2, 20));
    await trackpad.panZoomEnd();
    await tester.pump();
    expect(session.volumeDeltas.single, closeTo(4.6, .001));
    expect(find.byKey(const ValueKey('player-volume-hud')), findsOneWidget);

    Future<void> pinch(int at) async {
      await trackpad.panZoomStart(
        _picture,
        timeStamp: Duration(milliseconds: at),
      );
      await trackpad.panZoomUpdate(
        _picture,
        pan: const Offset(30, 24),
        scale: 1.1,
        timeStamp: Duration(milliseconds: at + 20),
      );
      await trackpad.panZoomUpdate(
        _picture,
        scale: 1.18,
        timeStamp: Duration(milliseconds: at + 40),
      );
      await trackpad.panZoomUpdate(
        _picture,
        scale: 1.3,
        timeStamp: Duration(milliseconds: at + 80),
      );
      await trackpad.panZoomEnd(timeStamp: Duration(milliseconds: at + 100));
      await tester.pumpAndSettle();
    }

    await pinch(1000);
    expect(fullscreen, isEmpty);
    session.setGestures(
      const VideoGestureSettings(trackpadPinchFullscreenEnabled: true),
    );
    await tester.pump();
    await pinch(2000);
    await pinch(2450);
    await pinch(3000);
    expect(fullscreen, [true, false]);
    expect(session.seekDeltas, hasLength(2));
    expect(session.volumeDeltas, hasLength(1));

    session.setGestures(
      const VideoGestureSettings(
        trackpadGesturesEnabled: false,
        trackpadPinchFullscreenEnabled: true,
      ),
    );
    await tester.pump();
    await pinch(4000);
    await trackpad.panZoomStart(_picture);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(0, 20));
    await trackpad.panZoomEnd();
    expect(fullscreen, [true, false]);
    expect(session.volumeDeltas, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _windows);

  testWidgets('mini picture separates trackpad gestures from window dragging', (
    tester,
  ) async {
    final fullscreen = <bool>[];
    final coordinator = _MiniWindowCoordinator();
    addTearDown(coordinator.dispose);
    final session = await pumpPlayer(
      tester,
      fullscreen,
      windowCoordinator: coordinator,
    );
    session.setGestures(
      const VideoGestureSettings(doubleClickFullscreen: false),
    );
    const channel = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    var drags = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isFullScreen') return false;
      if (call.method == 'startDragging') drags++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pump();

    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(_picture);
    await trackpad.panZoomUpdate(_picture, pan: const Offset(0, 30));
    await trackpad.panZoomEnd();
    await tester.pump();
    expect(session.volumeDeltas.single, closeTo(6.9, .001));
    expect(drags, 0);

    final mouse = await tester.startGesture(
      _picture,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(50, 0));
    await mouse.up();
    await tester.pump();
    expect(drags, 1);
    await doubleClick(tester);
    expect(coordinator.miniMode, isFalse);
    expect(fullscreen, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _windows);

  testWidgets('advanced settings expose original gesture and denoise choices', (
    tester,
  ) async {
    final session = await pumpPlayer(tester, [], size: const Size(680, 382));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('播放器更多设置'), findsOneWidget);

    Future<void> choose(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await choose('player-settings-tab-gestures');
    expect(find.text('鼠标操作'), findsOneWidget);
    expect(find.text('触控板手势'), findsOneWidget);
    for (final choice in VideoTrackpadGestureSensitivity.values) {
      expect(find.text(choice.displayName), findsOneWidget);
    }
    for (final key in [
      'double-click-fullscreen',
      'wheel-volume',
      'horizontal-seek',
      'vertical-volume',
      'pinch-fullscreen',
      'trackpad-enabled',
      'sensitivity-fast',
    ]) {
      await choose('player-gesture-$key');
    }
    final settings = session.options.gestures;
    expect(settings.doubleClickFullscreen, isFalse);
    expect(settings.mouseWheelVolumeEnabled, isTrue);
    expect(settings.trackpadGesturesEnabled, isFalse);
    expect(settings.trackpadHorizontalSeekEnabled, isFalse);
    expect(settings.trackpadVerticalVolumeEnabled, isFalse);
    expect(settings.trackpadPinchFullscreenEnabled, isTrue);
    expect(settings.sensitivity, VideoTrackpadGestureSensitivity.fast);

    await choose('player-settings-tab-video');
    expect(
      tester.getTopLeft(find.text('锐化')).dy,
      lessThan(tester.getTopLeft(find.text('降噪')).dy),
    );
    for (final mode in VideoDenoiseMode.values.reversed) {
      await choose('video-denoise-${mode.name}');
      expect(session.denoiseMode, mode);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _windows);
}

class _MiniWindowCoordinator extends PlayerWindowCoordinator {
  _MiniWindowCoordinator() : super(const DesktopPlayerWindowGateway());

  bool _mini = true;

  @override
  bool get miniMode => _mini;

  @override
  Future<bool> exitMiniMode() async {
    _mini = false;
    notifyListeners();
    return true;
  }
}

class _PlayerSession extends PlaybackSession {
  _PlayerSession(SourceRepository sources)
    : super(
        sources: sources,
        records: PlaybackRepository(sources.database),
        createEngine: FakeVideoEngine.new,
      );

  final volumeDeltas = <double>[];
  final seekDeltas = <Duration>[];
  final _decoder = FakeVideoEngine();

  @override
  Future<void> open(
    MediaIdentity identity, {
    Duration? at,
    PlaybackMediaSourceSelection? source,
  }) async {
    item = IndexedMedia(
      identity: identity,
      title: '手势测试影片',
      type: 'movie',
      bytes: 0,
      modified: DateTime(2026),
    );
    loading = false;
    engine = _decoder;
    clock = const VideoClock(duration: Duration(minutes: 2), volume: 50);
    timeline.value = clock;
    notifyListeners();
  }

  @override
  Future<void> adjustGestureVolume(double delta) async {
    volumeDeltas.add(delta);
    clock = VideoClock(duration: clock.duration, volume: clock.volume + delta);
    timeline.value = clock;
  }

  @override
  Future<void> seekByGesture(Duration delta) async => seekDeltas.add(delta);

  void setGestures(VideoGestureSettings gestures) {
    options = options.copyWith(gestures: gestures);
    notifyListeners();
  }

  @override
  Future<void> changeOptions(
    PlaybackOptions Function(PlaybackOptions) change,
  ) async {
    options = change(options);
    notifyListeners();
  }

  @override
  Future<void> setDenoiseMode(VideoDenoiseMode mode) async {
    denoiseMode = mode;
    notifyListeners();
  }
}
