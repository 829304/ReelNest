import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/api/emby/emby_quality.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/online_subtitle_service.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/online_subtitle.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_pip_overlay.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_page.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_panels.dart';
import 'package:reelnest/player/video_playback_stats.dart';
import 'package:reelnest/player/video_tracks.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_video_engine.dart';
import 'support/test_database.dart';

class _EmptySubtitleService extends OnlineSubtitleService {
  @override
  Future<OnlineSubtitleSearch> search(
    OnlineSubtitleQuery query,
    OnlineSubtitleSettings settings,
    ScanCancellation cancellation,
  ) async => const OnlineSubtitleSearch([], []);
}

class _StatsVideoEngine extends FakeVideoEngine implements VideoStatsEngine {
  int reads = 0;
  VideoPlaybackStats stats = const VideoPlaybackStats(
    estimatedFps: 24,
    decoderDroppedFrames: 0,
    outputDroppedFrames: 4,
    hardwareDecoder: 'videotoolbox',
    renderPasses: [
      VideoRenderPass(
        name: 'fresh · Upload',
        lastMilliseconds: 1.25,
        averageMilliseconds: 1,
        peakMilliseconds: 3,
      ),
    ],
    forwardCacheBytes: 0,
    forwardCacheSeconds: 0,
    avSyncSeconds: -.012,
  );

  @override
  Future<VideoPlaybackStats> readPlaybackStats() async {
    reads++;
    return stats;
  }
}

class _TestPlaybackSession extends PlaybackSession {
  _TestPlaybackSession({
    required super.sources,
    required super.records,
    required super.createEngine,
    super.onCheckpoint,
    super.onlineSubtitleSettings,
    super.onlineSubtitleService,
    super.queueResolver,
  });

  List<EmbyVideoQuality> qualityOverride = const [];
  bool forceHttpStream = false;

  @override
  List<EmbyVideoQuality> get qualityOptions => qualityOverride;

  @override
  bool get httpStream => forceHttpStream || super.httpStream;

  @override
  Future<void> selectQuality(EmbyVideoQuality value) async {
    quality = value;
    notifyListeners();
  }
}

class _FakeCoordinator implements IosPlaybackCoordinator {
  _FakeCoordinator(this._session);

  final PlaybackSession _session;
  final _sessionListenable = ValueNotifier<PlaybackSession?>(null);
  final _checkpoints = StreamController<MediaIdentity>.broadcast();
  int closeCalls = 0;
  bool failSave = false;
  bool discardUsed = false;

  @override
  PlaybackSession? get session => _sessionListenable.value;

  @override
  ValueListenable<PlaybackSession?> get sessionListenable => _sessionListenable;

  @override
  Stream<MediaIdentity> get checkpointChanges => _checkpoints.stream;

  void emitCheckpoint(MediaIdentity id) {
    if (!_checkpoints.isClosed) _checkpoints.add(id);
  }

  @override
  Future<PlaybackSession> open(
    MediaIdentity identity, {
    Future<void> Function()? waitForSurface,
  }) async {
    _sessionListenable.value = _session;
    _session.waitForSurface = waitForSurface;
    await _session.open(identity);
    return _session;
  }

  @override
  Future<PlaybackSession?> close({bool discardProgress = false}) async {
    closeCalls++;
    if (discardProgress) discardUsed = true;
    if (failSave && !discardProgress) return _session;
    await _session.close(discardProgress: discardProgress);
    _sessionListenable.value = null;
    return null;
  }

  Future<void> dispose() async {
    await _checkpoints.close();
    _sessionListenable.dispose();
  }
}

void main() {
  late Directory sandbox;
  late SourceRepository sources;
  late MediaIdentity film;
  late _StatsVideoEngine engine;
  late List<_StatsVideoEngine> engines;
  VideoQueue? queueOverride;
  late _TestPlaybackSession session;
  late _FakeCoordinator coordinator;
  var cleaned = false;

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() done, {
    String? reason,
  }) async {
    for (var i = 0; i < 400; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      if (done()) return;
    }
    fail(reason ?? 'Player state did not settle');
  }

  Future<void> tapSurface(WidgetTester tester, Offset position) async {
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 380));
  }

  Future<void> doubleTap(WidgetTester tester, Offset position) async {
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 80));
  }

  Future<void> ensureControls(WidgetTester tester) async {
    final opacity = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('ios-player-controls')),
    );
    if (opacity.opacity < 1) {
      await tapSurface(tester, const Offset(60, 300));
      await tester.pump();
    }
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('ios-player-controls')),
          )
          .opacity,
      1,
    );
  }

  setUp(() async {
    cleaned = false;
    sandbox = await Directory.systemTemp.createTemp('reelnest-ios-player-');
    await File(p.join(sandbox.path, 'Film.mkv'))
        .writeAsString('fake engine fixture');
    sources = SourceRepository(
      database: memoryLibraryDatabase(),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      identityLookup: (_) async => 'ios-player-volume',
    );
    final source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Test',
      location: sandbox.path,
      minimumFileSize: 0,
    );
    await sources.scan(source.id);
    film = (sourceId: source.id, localId: 'Film.mkv');
    engine = _StatsVideoEngine();
    engines = [engine];
    queueOverride = null;
    var nextEngine = 0;
    late _FakeCoordinator created;
    session = _TestPlaybackSession(
      sources: sources,
      records: PlaybackRepository(sources.database),
      onlineSubtitleSettings: FakeOnlineSubtitleSettingsRepository(
        PlayerPreferencesRepository(sources.database),
      ),
      onlineSubtitleService: _EmptySubtitleService(),
      onCheckpoint: (id) => created.emitCheckpoint(id),
      queueResolver: (selected) async =>
          queueOverride ?? VideoQueue(sequence: [selected], items: [selected]),
      createEngine: () {
        if (nextEngine < engines.length) return engines[nextEngine++];
        final created = _StatsVideoEngine();
        engines.add(created);
        nextEngine++;
        return created;
      },
    );
    created = coordinator = _FakeCoordinator(session);
  });

  tearDown(() {
    if (!cleaned) {
      session.dispose();
      unawaited(sources.close());
      unawaited(sandbox.delete(recursive: true));
    }
  });

  Future<void> cleanup(WidgetTester tester) async {
    cleaned = true;
    await tester.runAsync(() async {
      if (!session.isClosed) {
        await session.close();
      }
      session.dispose();
      await sources.close();
      expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
      await sandbox.delete(recursive: true);
    });
  }

  Widget hostPage({IosPlaybackRequest? request, Widget? home}) {
    final page = IosPlayerPage(
      request:
          request ??
          IosPlaybackRequest(identity: film, title: '测试电影', subtitle: '第1集'),
      backend: coordinator,
    );
    return ProviderScope(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      child: CupertinoApp(home: home ?? page),
    );
  }

  Widget pipHost(
    GlobalKey<NavigatorState> navigatorKey,
    IosPlaybackRequest request,
  ) {
    Widget player() => IosPlayerPage(request: request, backend: coordinator);
    return ProviderScope(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      child: CupertinoApp(
        navigatorKey: navigatorKey,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            Positioned.fill(
              child: Consumer(
                builder: (context, ref, _) {
                  final active = ref.watch(
                    iosPipControllerProvider.select((state) => state != null),
                  );
                  if (!active) return const SizedBox.shrink();
                  return IosPlayerPipOverlay(
                    onRestore: (pip) {
                      ref.read(iosPipControllerProvider.notifier).clear();
                      if (pip.session.isClosed) return;
                      final next = IosPlaybackRequest(
                        identity:
                            pip.session.item?.identity ?? pip.request.identity,
                        title: pip.request.title,
                        subtitle: pip.request.subtitle,
                      );
                      unawaited(
                        navigatorKey.currentState!.push(
                          CupertinoPageRoute<void>(
                            builder: (_) => IosPlayerPage(
                              request: next,
                              backend: coordinator,
                            ),
                          ),
                        ),
                      );
                    },
                    resolveDialogContext: () =>
                        navigatorKey.currentState?.overlay?.context,
                  );
                },
              ),
            ),
          ],
        ),
        home: Builder(
          builder: (context) => CupertinoPageScaffold(
            child: Center(
              child: CupertinoButton(
                key: const ValueKey('launch-player'),
                onPressed: () => unawaited(
                  navigatorKey.currentState!.push(
                    CupertinoPageRoute<void>(builder: (_) => player()),
                  ),
                ),
                child: const Text('打开播放器'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> runNextQueueScenario(
    WidgetTester tester, {
    required String itemType,
    required String firstTitle,
    required String secondTitle,
    required String requestTitle,
    required String expectedLabel,
    required String expectedDetail,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final secondId = (sourceId: film.sourceId, localId: 'Film2.mkv');
    late IndexedMedia first;
    late IndexedMedia second;
    await tester.runAsync(() async {
      await File(p.join(sandbox.path, 'Film2.mkv'))
          .writeAsString('fake engine fixture 2');
      await sources.scan(film.sourceId);
      final rawFirst = await sources.media(film);
      final rawSecond = await sources.media(secondId);
      first = IndexedMedia(
        identity: film,
        title: firstTitle,
        type: itemType,
        bytes: rawFirst.bytes,
        modified: rawFirst.modified,
        parentId: itemType == 'episode' ? 'series-1' : null,
        seasonNumber: itemType == 'episode' ? 1 : null,
        episodeNumber: itemType == 'episode' ? 1 : null,
        updatedAt: rawFirst.updatedAt,
        remote: rawFirst.remote,
      );
      second = IndexedMedia(
        identity: secondId,
        title: secondTitle,
        type: itemType,
        bytes: rawSecond.bytes,
        modified: rawSecond.modified,
        parentId: itemType == 'episode' ? 'series-1' : null,
        seasonNumber: itemType == 'episode' ? 1 : null,
        episodeNumber: itemType == 'episode' ? 2 : null,
        updatedAt: rawSecond.updatedAt,
        remote: rawSecond.remote,
      );
    });
    queueOverride = VideoQueue(
      sequence: [first, second],
      items: [first, second],
    );
    await tester.pumpWidget(
      hostPage(
        request: IosPlaybackRequest(identity: film, title: requestTitle),
      ),
    );
    await waitUntil(
      tester,
      () =>
          session.engine != null &&
          !session.loading &&
          find
              .byKey(const ValueKey('ios-player-surface'))
              .evaluate()
              .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await ensureControls(tester);
    expect(find.byKey(const ValueKey('ios-player-next')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-player-next')));
    await tester.pump();
    await waitUntil(
      tester,
      () =>
          engines.length == 2 &&
          session.item?.identity == secondId &&
          !session.loading &&
          session.error == null,
      reason: 'Next queue item did not open',
    );
    await tester.pump();
    await tester.pump();
    expect(engines[0].disposals, 1);
    expect(engines[1].openedPath, endsWith('Film2.mkv'));
    expect(engines[1].clock.playing, isTrue);
    expect(find.byKey(const ValueKey('ios-player-next')), findsNothing);
    expect(find.text(expectedLabel), findsOneWidget);
    expect(find.text(expectedDetail), findsOneWidget);
    await ensureControls(tester);
    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitUntil(
      tester,
      () => coordinator.closeCalls == 1 && session.isClosed,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await cleanup(tester);
  }

  testWidgets(
    'iOS next episode control switches queue item and hides on the last one',
    (tester) async => runNextQueueScenario(
      tester,
      itemType: 'episode',
      firstTitle: '第1集',
      secondTitle: '第2集',
      requestTitle: '测试剧集',
      expectedLabel: '下一集',
      expectedDetail: 'S01E02',
    ),
  );

  testWidgets(
    'iOS next part control labels multi-part movies and switches parts',
    (tester) async => runNextQueueScenario(
      tester,
      itemType: 'movie',
      firstTitle: '测试电影 - CD1',
      secondTitle: '测试电影 - CD2',
      requestTitle: '测试电影',
      expectedLabel: '下一部',
      expectedDetail: 'CD2',
    ),
  );

  test('iOS network speed formatting keeps zero and unknown distinct', () {
    expect(formatIosPlayerNetworkSpeed(null), '-- KB/s');
    expect(formatIosPlayerNetworkSpeed(0), '0 KB/s');
    expect(formatIosPlayerNetworkSpeed(-5), '0 KB/s');
    expect(formatIosPlayerNetworkSpeed(1536), '1.5 KB/s');
    expect(formatIosPlayerNetworkSpeed(20 * 1024), '20 KB/s');
    expect(formatIosPlayerNetworkSpeed(2 * 1024 * 1024), '2.0 MB/s');
  });

  test('iOS playback rate labels match the speed presets', () {
    expect(iosPlayerPlaybackRatePresets.first, .5);
    expect(iosPlayerPlaybackRatePresets.last, 3.0);
    expect(formatIosPlaybackRate(.5), '0.5x');
    expect(formatIosPlaybackRate(.75), '0.75x');
    expect(formatIosPlaybackRate(1), '1.0x');
    expect(formatIosPlaybackRate(1.25), '1.25x');
    expect(formatIosPlaybackRate(1.5), '1.5x');
    expect(formatIosPlaybackRate(2), '2.0x');
    expect(formatIosPlaybackRate(3), '3.0x');
    expect(formatIosPlaybackRate(double.nan), '1.0x');
    expect(formatIosPlaybackRate(9), '3.0x');
  });

  test('iOS network speed HUD visibility follows remote playback rules', () {
    bool show({
      bool remote = true,
      bool local = false,
      bool loading = false,
      bool error = false,
      bool locked = false,
      bool controls = true,
      bool playing = true,
    }) => shouldShowIosNetworkSpeed(
      remoteMedia: remote,
      localFile: local,
      loading: loading,
      hasError: error,
      controlsLocked: locked,
      controlsVisible: controls,
      playing: playing,
    );
    expect(show(), isTrue);
    expect(show(controls: false, playing: true), isFalse);
    expect(show(controls: false, loading: true), isTrue);
    expect(show(controls: false, error: true), isTrue);
    expect(show(remote: false), isFalse);
    expect(show(local: true), isFalse);
    expect(show(locked: true, controls: false, loading: true), isFalse);
  });

  testWidgets(
    'iOS player controls, double tap, swipe seek, brightness, volume and lock',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(hostPage());
      await waitUntil(
        tester,
        () =>
            session.engine != null &&
            !session.loading &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('ios-player-page')), findsOneWidget);
      expect(find.text('测试电影'), findsOneWidget);
      expect(find.text('第1集'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-player-play-pause')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ios-player-next')), findsNothing);
      expect(engine.clock.playing, isTrue);

      // Controls auto-hide while playing and come back on a surface tap.
      await tester.pump(const Duration(seconds: 4));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('ios-player-controls')),
            )
            .opacity,
        0,
      );
      await tapSurface(tester, const Offset(60, 300));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('ios-player-controls')),
            )
            .opacity,
        1,
      );

      // Center button pauses and resumes playback.
      await tester.tap(find.byKey(const ValueKey('ios-player-play-pause')));
      await tester.pump();
      await waitUntil(tester, () => !engine.clock.playing);
      await tester.tap(find.byKey(const ValueKey('ios-player-play-pause')));
      await tester.pump();
      await waitUntil(tester, () => engine.clock.playing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 200));

      // Double tap right/left seeks by exactly ten seconds.
      engine.emit(position: const Duration(seconds: 30));
      await tester.pump();
      await doubleTap(tester, const Offset(320, 300));
      await waitUntil(
        tester,
        () => engine.clock.position == const Duration(seconds: 40),
        reason: 'Double tap right did not seek +10s',
      );
      expect(find.text('+10 秒'), findsOneWidget);
      await doubleTap(tester, const Offset(60, 300));
      await waitUntil(
        tester,
        () => engine.clock.position == const Duration(seconds: 30),
        reason: 'Double tap left did not seek -10s',
      );
      expect(find.text('-10 秒'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));

      // Horizontal swipe previews and commits a seek on release.
      await tester.dragFrom(const Offset(120, 300), const Offset(120, 0));
      await tester.pump();
      await waitUntil(
        tester,
        () => engine.clock.position > const Duration(seconds: 45),
        reason: 'Horizontal swipe did not seek forward',
      );

      // Left vertical gesture only dims the player overlay.
      await tester.dragFrom(const Offset(60, 300), const Offset(0, 160));
      await tester.pump();
      final brightness = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('ios-player-brightness')),
      );
      expect(brightness.color.a, greaterThan(.1));
      await tester.pump(const Duration(milliseconds: 1300));
      expect(find.byKey(const ValueKey('ios-player-hud')), findsNothing);
      expect(
        find.byKey(const ValueKey('ios-player-brightness')),
        findsOneWidget,
      );

      // Right vertical gesture changes playback volume.
      final beforeVolume = engine.clock.volume;
      await tester.dragFrom(const Offset(330, 300), const Offset(0, 140));
      await tester.pump();
      await waitUntil(
        tester,
        () => (engine.clock.volume - beforeVolume).abs() > 5,
        reason: 'Vertical volume gesture did not change volume',
      );
      expect(engine.clock.volume, lessThan(beforeVolume));

      // Timeline tap seeks to the tapped fraction.
      await ensureControls(tester);
      final progressRect = tester.getRect(
        find.byKey(const ValueKey('ios-player-progress')),
      );
      await tester.tapAt(
        Offset(
          progressRect.left + progressRect.width * .25,
          progressRect.center.dy,
        ),
      );
      await tester.pump();
      await waitUntil(
        tester,
        () =>
            engine.clock.position.inSeconds >= 24 &&
            engine.clock.position.inSeconds <= 26,
        reason: 'Progress bar tap did not seek to 25%',
      );

      // Lock hides every control and disables gestures until unlocked.
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-lock')));
      await tester.pump();
      expect(find.byKey(const ValueKey('ios-player-lock')), findsNothing);
      expect(find.byKey(const ValueKey('ios-player-unlock')), findsOneWidget);
      final lockedPosition = engine.clock.position;
      await doubleTap(tester, const Offset(320, 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(engine.clock.position, lockedPosition);
      await tester.tap(find.byKey(const ValueKey('ios-player-unlock')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('ios-player-unlock')), findsNothing);
      expect(
        find.byKey(const ValueKey('ios-player-play-pause')),
        findsOneWidget,
      );

      // Back closes the session and flushes local progress.
      await tester.tap(find.byKey(const ValueKey('ios-player-back')));
      await tester.pump();
      await waitUntil(tester, () => coordinator.closeCalls == 1);
      await waitUntil(tester, () => session.isClosed);
      expect(engine.disposals, 1);
      final saved = await tester.runAsync(
        () => PlaybackRepository(sources.database).read(film),
      );
      expect(saved!.position.inSeconds, inInclusiveRange(24, 26));
      await cleanup(tester);
    },
  );

  testWidgets('iOS player back button pops route after saving progress', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final request = IosPlaybackRequest(identity: film, title: '返回测试');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: CupertinoApp(
          home: Builder(
            builder: (context) => CupertinoPageScaffold(
              child: Center(
                child: CupertinoButton(
                  key: const ValueKey('launch-player'),
                  onPressed: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) =>
                          IosPlayerPage(request: request, backend: coordinator),
                    ),
                  ),
                  child: const Text('打开播放器'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('launch-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await waitUntil(
      tester,
      () =>
          session.engine != null &&
          !session.loading &&
          find
              .byKey(const ValueKey('ios-player-surface'))
              .evaluate()
              .isNotEmpty,
    );
    engine.emit(position: const Duration(seconds: 42));
    await tester.pump();
    expect(session.clock.position, const Duration(seconds: 42));

    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitUntil(tester, () => coordinator.closeCalls == 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('ios-player-page')), findsNothing);
    expect(find.byKey(const ValueKey('launch-player')), findsOneWidget);
    expect(engine.disposals, 1);
    final saved = await tester.runAsync(
      () => PlaybackRepository(sources.database).read(film),
    );
    expect(saved!.position, const Duration(seconds: 42));
    await cleanup(tester);
  });

  testWidgets('iOS player save failure offers retry and discard progress', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    coordinator.failSave = true;
    await tester.pumpWidget(hostPage());
    await waitUntil(
      tester,
      () =>
          session.engine != null &&
          !session.loading &&
          find
              .byKey(const ValueKey('ios-player-surface'))
              .evaluate()
              .isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitUntil(
      tester,
      () => find
          .byKey(const ValueKey('ios-player-save-error'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('放弃进度并退出'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-player-save-retry')));
    await tester.pump();
    await waitUntil(tester, () => coordinator.closeCalls == 2);
    await waitUntil(
      tester,
      () => find
          .byKey(const ValueKey('ios-player-save-error'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('ios-player-save-discard')));
    await tester.pump();
    await waitUntil(
      tester,
      () => coordinator.closeCalls >= 3 && session.isClosed,
    );
    expect(coordinator.discardUsed, isTrue);
    await cleanup(tester);
  });

  testWidgets(
    'iOS player audio, subtitle, quality and stats panels read only live state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      engine.emitTracks(
        audio: const [
          VideoTrack(
            id: 1,
            type: 'audio',
            title: 'English',
            language: 'eng',
            codec: 'aac',
          ),
          VideoTrack(
            id: 2,
            type: 'audio',
            title: '中文',
            language: 'chi',
            codec: 'ac3',
          ),
        ],
        subtitles: const [
          VideoTrack(id: 3, type: 'subtitle', title: '简体中文', language: 'chi'),
          VideoTrack(
            id: 4,
            type: 'subtitle',
            title: 'External',
            language: 'eng',
            external: true,
            externalFilename: '/tmp/external.srt',
          ),
        ],
        audioId: 1,
        subtitleId: 3,
      );
      session.qualityOverride = const [
        EmbyVideoQuality.source,
        EmbyVideoQuality(
          id: '1080-5800000',
          label: '高清 1080P',
          detail: '1920x1080 · 5.8 Mbps',
          width: 1920,
          height: 1080,
          bitrate: 5800000,
        ),
      ];

      Future<void> openPanel(String key) async {
        await ensureControls(tester);
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      Future<void> closePanel() async {
        await tester.tap(find.byKey(const ValueKey('ios-player-panel-close')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await tester.pumpWidget(hostPage());
      await waitUntil(
        tester,
        () =>
            session.engine != null &&
            !session.loading &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('ios-player-quality')), findsOneWidget);

      // Audio tracks: choose a track and see the engine update.
      await openPanel('ios-player-audio');
      expect(
        find.byKey(const ValueKey('ios-player-panel-audio')),
        findsOneWidget,
      );
      expect(find.text('自动选择'), findsOneWidget);
      expect(find.text('ENG · English · AAC'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-audio-track-2')));
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.audioId == 2);
      await closePanel();
      expect(find.text('自动选择'), findsNothing);

      // Speed panel: preset applies live and highlights the active rate.
      await openPanel('ios-player-speed');
      expect(
        find.byKey(const ValueKey('ios-player-panel-speed')),
        findsOneWidget,
      );
      Text speedValue() => tester.widget<Text>(
        find.byKey(const ValueKey('ios-player-speed-current-value')),
      );
      expect(speedValue().data, '1.0x');
      final fastOption = find.byKey(const ValueKey('ios-player-speed-1.5'));
      await tester.ensureVisible(fastOption);
      await tester.pump();
      await tester.tap(fastOption);
      await tester.pump();
      await waitUntil(tester, () => (engine.clock.rate - 1.5).abs() < .001);
      await tester.pump();
      expect(speedValue().data, '1.5x');
      expect(session.playbackRate.value, closeTo(1.5, .001));
      expect(engine.clock.playing, isTrue);
      final resetSpeed = find.byKey(const ValueKey('ios-player-speed-1.0'));
      await tester.ensureVisible(resetSpeed);
      await tester.pump();
      await tester.tap(resetSpeed);
      await tester.pump();
      await waitUntil(tester, () => (engine.clock.rate - 1).abs() < .001);
      await tester.pump();
      expect(speedValue().data, '1.0x');
      await closePanel();

      // Subtitles: select external track, adjust and reset the delay.
      await openPanel('ios-player-subtitles');
      expect(find.text('关闭字幕'), findsOneWidget);
      expect(find.text('字幕延迟'), findsOneWidget);
      final externalRow = find.byKey(
        const ValueKey('ios-player-subtitle-external-4'),
      );
      await tester.ensureVisible(externalRow);
      await tester.pump();
      await tester.tap(externalRow);
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.subtitleId == 4);
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-delay-plus')),
      );
      await tester.pump();
      await waitUntil(
        tester,
        () => (engine.tracks.subtitleDelay - .1).abs() < .001,
      );
      await tester.pump();
      expect(find.text('+0.1 秒'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-delay-reset')),
      );
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.subtitleDelay == 0);
      await tester.pump();
      expect(find.text('0.0 秒'), findsOneWidget);
      await closePanel();

      // Quality options come from the session and dismiss the sheet on pick.
      await openPanel('ios-player-quality');
      expect(find.text('高清 1080P'), findsOneWidget);
      expect(find.text('1920x1080 · 5.8 Mbps'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ios-player-quality-1080-5800000')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await waitUntil(tester, () => session.quality.id == '1080-5800000');
      expect(
        find.byKey(const ValueKey('ios-player-panel-quality')),
        findsNothing,
      );

      // Stats sample about once per second while the panel is open only.
      await openPanel('ios-player-stats');
      await waitUntil(tester, () => engine.reads == 1);
      await tester.pump();
      expect(find.text('24.00 FPS（估算）'), findsOneWidget);
      expect(find.text('videotoolbox'), findsOneWidget);
      expect(find.text('-12.0 ms'), findsOneWidget);
      expect(find.text('字节 0 B · 时长 约 0.0 s'), findsOneWidget);
      expect(
        find.text('最近 1.250 ms · 平均 1.000 ms · 峰值 3.000 ms'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ios-player-stats-state')),
          matching: find.text('播放中'),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      await waitUntil(tester, () => engine.reads >= 2);
      await closePanel();
      final readsAfterClose = engine.reads;
      await tester.pump(const Duration(seconds: 2));
      expect(engine.reads, readsAfterClose);

      // Unknown values are placeholders, never zero, and no VO passes is
      // reported as unavailable rather than fabricated timings.
      engine.stats = const VideoPlaybackStats();
      await openPanel('ios-player-stats');
      await waitUntil(tester, () => engine.reads > readsAfterClose);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ios-player-stats-fps')),
          matching: find.text('--'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ios-player-stats-decoder-drops')),
          matching: find.text('--'),
        ),
        findsOneWidget,
      );
      expect(find.text('-- · 当前 VO 未提供统计'), findsOneWidget);
      expect(find.text('字节 -- · 时长 --'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ios-player-stats-avsync')),
          matching: find.text('--'),
        ),
        findsOneWidget,
      );
      await closePanel();
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-back')));
      await tester.pump();
      await waitUntil(
        tester,
        () => coordinator.closeCalls == 1 && session.isClosed,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS speed HUD shows remote readings only and follows control visibility',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      double speedOpacity() => tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('ios-player-speed-hud')),
          )
          .opacity;

      await tester.pumpWidget(hostPage());
      await waitUntil(
        tester,
        () =>
            session.engine != null &&
            !session.loading &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await ensureControls(tester);
      expect(speedOpacity(), 0);

      // Local indexed files never report network speed.
      engine.emit(networkBytesPerSecond: 20480);
      await tester.pump();
      expect(find.text('20 KB/s'), findsOneWidget);
      expect(speedOpacity(), 0);

      session.forceHttpStream = true;
      final savedPath = session.filePath;
      session.filePath = null;
      // A surface tap rebuilds the page with the new remote/local flags.
      await tapSurface(tester, const Offset(60, 300));
      await tapSurface(tester, const Offset(60, 300));
      expect(speedOpacity(), 1);
      engine.emit(networkBytesPerSecond: 20480);
      await tester.pump();
      expect(find.text('20 KB/s'), findsOneWidget);

      engine.emit(networkBytesPerSecond: 0);
      await tester.pump();
      expect(find.text('0 KB/s'), findsOneWidget);

      engine.emit(clearNetworkSpeed: true);
      await tester.pump();
      expect(find.text('-- KB/s'), findsOneWidget);

      // Playing with controls hidden hides the HUD until controls return.
      await tapSurface(tester, const Offset(60, 300));
      expect(speedOpacity(), 0);
      await tapSurface(tester, const Offset(60, 300));
      expect(speedOpacity(), 1);

      // Locking the controls hides the HUD too.
      await tester.tap(find.byKey(const ValueKey('ios-player-lock')));
      await tester.pump();
      expect(speedOpacity(), 0);
      await tester.tap(find.byKey(const ValueKey('ios-player-unlock')));
      await tester.pump();

      session.filePath = savedPath;
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-back')));
      await tester.pump();
      await waitUntil(
        tester,
        () => coordinator.closeCalls == 1 && session.isClosed,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS player hands off to the PiP window, restores and closes cleanly',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final navigatorKey = GlobalKey<NavigatorState>();
      final request = IosPlaybackRequest(identity: film, title: '画中画测试');
      await tester.pumpWidget(pipHost(navigatorKey, request));
      await tester.tap(find.byKey(const ValueKey('launch-player')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await waitUntil(
        tester,
        () =>
            session.engine != null &&
            !session.loading &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 50));

      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-pip')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('ios-player-page')), findsNothing);
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-pip-surface')), findsOneWidget);
      expect(coordinator.closeCalls, 0);
      expect(session.isClosed, isFalse);
      expect(engine.disposals, 0);
      expect(engine.clock.playing, isTrue);
      expect(find.byKey(const ValueKey('launch-player')), findsOneWidget);

      // The floating window can be dragged within the safe area.
      final before = tester.getRect(
        find.byKey(const ValueKey('ios-pip-overlay')),
      );
      await tester.drag(
        find.byKey(const ValueKey('ios-pip-overlay')),
        const Offset(-80, -120),
      );
      await tester.pump();
      final after = tester.getRect(
        find.byKey(const ValueKey('ios-pip-overlay')),
      );
      expect(after.left, closeTo(before.left - 80, 20));
      expect(after.top, closeTo(before.top - 120, 20));

      // Tapping the window restores the full player with the same session.
      await tester.tap(find.byKey(const ValueKey('ios-pip-overlay')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await waitUntil(
        tester,
        () =>
            find
                .byKey(const ValueKey('ios-player-page'))
                .evaluate()
                .isNotEmpty &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsNothing);
      expect(coordinator.closeCalls, 0);
      expect(engine.disposals, 0);
      expect(engine.clock.playing, isTrue);

      await tester.tap(find.byKey(const ValueKey('ios-player-back')));
      await tester.pump();
      await waitUntil(
        tester,
        () => coordinator.closeCalls == 1 && session.isClosed,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('ios-player-page')), findsNothing);
      expect(find.byKey(const ValueKey('launch-player')), findsOneWidget);
      expect(engine.disposals, 1);
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS PiP close offers the same save failure retry and discard path',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final navigatorKey = GlobalKey<NavigatorState>();
      final request = IosPlaybackRequest(identity: film, title: '画中画关闭');
      await tester.pumpWidget(pipHost(navigatorKey, request));
      await tester.tap(find.byKey(const ValueKey('launch-player')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await waitUntil(
        tester,
        () =>
            session.engine != null &&
            !session.loading &&
            find
                .byKey(const ValueKey('ios-player-surface'))
                .evaluate()
                .isNotEmpty,
      );
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-pip')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsOneWidget);

      coordinator.failSave = true;
      await tester.tap(find.byKey(const ValueKey('ios-pip-close')));
      await tester.pump();
      await waitUntil(
        tester,
        () => find
            .byKey(const ValueKey('ios-player-save-error'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text('放弃进度并退出'), findsOneWidget);
      expect(coordinator.closeCalls, 1);
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-save-retry')));
      await tester.pump();
      await waitUntil(tester, () => coordinator.closeCalls == 2);
      await waitUntil(
        tester,
        () => find
            .byKey(const ValueKey('ios-player-save-error'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.tap(find.byKey(const ValueKey('ios-player-save-discard')));
      await tester.pump();
      await waitUntil(
        tester,
        () => coordinator.closeCalls == 3 && session.isClosed,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(coordinator.discardUsed, isTrue);
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsNothing);
      expect(find.byKey(const ValueKey('launch-player')), findsOneWidget);
      await cleanup(tester);
    },
  );
}
