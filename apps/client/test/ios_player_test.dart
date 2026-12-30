import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/api/emby/emby_quality.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/online_subtitle_payload.dart';
import 'package:reelnest/features/playback/data/online_subtitle_service.dart';
import 'package:reelnest/features/playback/data/playback_marker_repository.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/video_screenshot_store.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/online_subtitle.dart';
import 'package:reelnest/features/playback/domain/playback_marker.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';
import 'package:reelnest/features/playback/domain/video_display_settings.dart';
import 'package:reelnest/features/playback/domain/video_equalizer_settings.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/domain/video_screenshot.dart';
import 'package:reelnest/features/playback/domain/video_subtitle_settings.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_pip_overlay.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_page.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_panels.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_screenshot_sheet.dart';
import 'package:reelnest/platform/ios_screenshot_saver.dart';
import 'package:reelnest/player/video_equalizer_engine.dart';
import 'package:reelnest/player/video_screenshot_engine.dart';
import 'package:reelnest/player/video_display_settings_engine.dart';
import 'package:reelnest/player/video_playback_stats.dart';
import 'package:reelnest/player/video_timeline.dart';
import 'package:reelnest/player/video_tracks.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_video_engine.dart';
import 'support/test_database.dart';

final _testPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _TestOnlineSubtitleService extends OnlineSubtitleService {
  List<OnlineSubtitleResult> results = const [];
  int searchCalls = 0;
  int downloadCalls = 0;

  @override
  Future<OnlineSubtitleSearch> search(
    OnlineSubtitleQuery query,
    OnlineSubtitleSettings settings,
    ScanCancellation cancellation,
  ) async {
    searchCalls++;
    return OnlineSubtitleSearch(results, const []);
  }

  @override
  Future<OnlineSubtitlePayload> download(
    OnlineSubtitleResult result,
    OnlineSubtitleSettings settings,
    ScanCancellation token,
  ) async {
    downloadCalls++;
    return OnlineSubtitlePayload(
      Uint8List.fromList(
        utf8.encode('1\n00:00:00,000 --> 00:00:01,000\nHello\n'),
      ),
      'srt',
    );
  }
}

class _StatsVideoEngine extends FakeVideoEngine
    implements
        VideoStatsEngine,
        VideoDisplayEngine,
        VideoEqualizerEngine,
        VideoScreenshotEngine {
  @override
  VideoDisplaySettings displaySettings = const VideoDisplaySettings();
  final List<VideoDisplaySettings> displayHistory = [];
  @override
  VideoEqualizerSettings equalizerSettings = const VideoEqualizerSettings();
  final screenshotModes = <VideoScreenshotMode>[];

  @override
  Future<void> setEqualizerSettings(VideoEqualizerSettings value) async {
    if (failControl) throw StateError('equalizer command failed');
    equalizerSettings = value;
  }

  @override
  Future<Uint8List> captureCurrentFrame(VideoScreenshotMode mode) async {
    screenshotModes.add(mode);
    return _testPng;
  }

  @override
  Future<void> setDisplaySettings(VideoDisplaySettings value) async {
    if (failControl) throw StateError('display command failed');
    displaySettings = value;
    displayHistory.add(value);
  }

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
    super.persistPlaybackAdjustments,
    super.screenshotStore,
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

  void showNoticeError(String message) {
    controlError = message;
    notifyListeners();
  }

  void clearNoticeError() {
    controlError = null;
    notifyListeners();
  }
}

class _FakeCoordinator implements IosPlaybackCoordinator {
  _FakeCoordinator(this._session);

  final PlaybackSession _session;
  final _sessionListenable = ValueNotifier<PlaybackSession?>(null);
  final _checkpoints = StreamController<MediaIdentity>.broadcast();
  int closeCalls = 0;
  int openCalls = 0;
  Completer<void>? openGate;
  Object? openError;
  bool failSave = false;
  bool discardUsed = false;
  PlaybackMediaSourceSelection? lastSource;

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
    Duration? startAt,
    PlaybackMediaSourceSelection? source,
  }) async {
    openCalls++;
    lastSource = source;
    final gate = openGate;
    if (gate != null) await gate.future;
    final failure = openError;
    if (failure != null) throw failure;
    _sessionListenable.value = _session;
    _session.waitForSurface = waitForSurface;
    await _session.open(identity, at: startAt, source: source);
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

class _FakeScreenshotSaver implements IosScreenshotSaver {
  final saved = <Uint8List>[];
  bool fail = false;

  @override
  Future<void> saveToPhotos(Uint8List png) async {
    if (fail) {
      throw const IosScreenshotFailure('无法保存到相册，请在系统设置中允许 ReelNest 添加照片。');
    }
    saved.add(png);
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
  late _TestOnlineSubtitleService subtitleService;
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
    subtitleService = _TestOnlineSubtitleService();
    var nextEngine = 0;
    late _FakeCoordinator created;
    session = _TestPlaybackSession(
      sources: sources,
      records: PlaybackRepository(sources.database),
      onlineSubtitleSettings: FakeOnlineSubtitleSettingsRepository(
        PlayerPreferencesRepository(sources.database),
      ),
      onlineSubtitleService: subtitleService,
      persistPlaybackAdjustments: false,
      screenshotStore: VideoScreenshotStore(
        directory: () async => Directory(p.join(sandbox.path, 'shots')),
      ),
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

  Future<void> closeViaBack(WidgetTester tester) async {
    await ensureControls(tester);
    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitUntil(
      tester,
      () => coordinator.closeCalls == 1 && session.isClosed,
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  Widget hostPage({
    IosPlaybackRequest? request,
    Widget? home,
    List<Override> overrides = const [],
  }) {
    final page = IosPlayerPage(
      request:
          request ??
          IosPlaybackRequest(identity: film, title: '测试电影', subtitle: '第1集'),
      backend: coordinator,
    );
    return ProviderScope(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        ...overrides,
      ],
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
    required String expectedPreviousDetail,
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
    expect(
      tester.getCenter(find.byKey(const ValueKey('ios-player-play-pause'))).dx,
      closeTo(393 / 2, .5),
    );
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
    expect(find.byKey(const ValueKey('ios-player-previous')), findsOneWidget);
    expect(find.text(expectedLabel), findsOneWidget);
    expect(find.text(expectedDetail), findsOneWidget);

    await ensureControls(tester);
    await tester.tap(find.byKey(const ValueKey('ios-player-previous')));
    await tester.pump();
    await waitUntil(
      tester,
      () =>
          engines.length == 3 &&
          session.item?.identity == film &&
          !session.loading &&
          session.error == null,
      reason: 'Previous queue item did not open',
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('ios-player-previous')), findsNothing);
    expect(find.byKey(const ValueKey('ios-player-next')), findsOneWidget);
    expect(find.text(expectedLabel.replaceFirst('下', '上')), findsOneWidget);
    expect(find.text(expectedPreviousDetail), findsOneWidget);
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
      expectedPreviousDetail: 'S01E01',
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
      expectedPreviousDetail: 'CD1',
    ),
  );

  testWidgets(
    'iOS bottom-left episode directory lists episodes and switches item',
    (tester) async {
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
          title: '第一集',
          type: 'episode',
          bytes: rawFirst.bytes,
          modified: rawFirst.modified,
          parentId: 'series-1',
          seasonNumber: 1,
          episodeNumber: 1,
          updatedAt: rawFirst.updatedAt,
          remote: rawFirst.remote,
        );
        second = IndexedMedia(
          identity: secondId,
          title: '第二集',
          type: 'episode',
          bytes: rawSecond.bytes,
          modified: rawSecond.modified,
          parentId: 'series-1',
          seasonNumber: 1,
          episodeNumber: 2,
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
          request: IosPlaybackRequest(
            identity: film,
            title: '测试剧集',
            subtitle: '第1集',
          ),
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
      expect(find.byKey(const ValueKey('ios-player-episodes')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-episodes')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey('ios-player-episode-rail')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-player-episode-rail-backdrop')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-player-directory-item-Film.mkv')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-player-directory-item-Film2.mkv')),
        findsOneWidget,
      );
      expect(find.text('第 1 集'), findsOneWidget);
      expect(find.text('第 2 集'), findsOneWidget);
      expect(find.text('第二集'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('ios-player-controls')),
            )
            .opacity,
        0,
      );

      await tester.tap(
        find.byKey(const ValueKey('ios-player-directory-item-Film2.mkv')),
      );
      await tester.pump();
      await waitUntil(
        tester,
        () =>
            engines.length == 2 &&
            session.item?.identity == secondId &&
            !session.loading &&
            session.error == null,
        reason: 'Directory selection did not switch the episode',
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('ios-player-episode-rail')),
        findsNothing,
      );
      expect(find.text('第 2 集'), findsOneWidget);

      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-episodes')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey('ios-player-episode-rail')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey('ios-player-episode-rail')),
        findsNothing,
      );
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
    'iOS bottom-right audio, subtitle and settings popovers read live state',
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
            id: 5,
            type: 'subtitle',
            title: 'English',
            language: 'eng',
          ),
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

      Future<void> openPopover(String key) async {
        await ensureControls(tester);
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      Future<void> dismissPopover() async {
        await tester.tapAt(const Offset(8, 250));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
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
      await ensureControls(tester);
      expect(
        find.byKey(const ValueKey('ios-player-subtitles')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ios-player-audio')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-player-settings')), findsOneWidget);

      // Audio popover: anchored above the bottom-right waveform button.
      await openPopover('ios-player-audio');
      final audioPopover = find.byKey(
        const ValueKey('ios-player-popover-audio'),
      );
      expect(audioPopover, findsOneWidget);
      final audioSize = tester.getSize(audioPopover);
      expect(audioSize.width, lessThanOrEqualTo(268));
      expect(audioSize.height, lessThanOrEqualTo(320));
      expect(find.text('自动选择'), findsOneWidget);
      expect(find.text('ENG · English · AAC'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-audio-track-2')));
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.audioId == 2);
      // Audio session adjustments live inside the audio popover.
      final audioSettings = find.byKey(
        const ValueKey('ios-player-audio-settings-toggle'),
      );
      await tester.ensureVisible(audioSettings);
      await tester.pump();
      await tester.tap(audioSettings);
      await tester.pump();
      final audioDelayPlus = find.byKey(
        const ValueKey('ios-player-audio-delay-plus'),
      );
      await tester.ensureVisible(audioDelayPlus);
      await tester.pump();
      await tester.tap(audioDelayPlus);
      await tester.pump();
      await waitUntil(
        tester,
        () => (session.timing.audioDelay - .1).abs() < .001,
      );
      await tester.pump();
      expect(find.text('+0.1 秒'), findsOneWidget);
      final audioDelayReset = find.byKey(
        const ValueKey('ios-player-audio-delay-reset'),
      );
      await tester.ensureVisible(audioDelayReset);
      await tester.pump();
      await tester.tap(audioDelayReset);
      await tester.pump();
      await waitUntil(tester, () => session.timing.audioDelay == 0);
      final boostPlus = find.byKey(
        const ValueKey('ios-player-audio-boost-plus'),
      );
      await tester.ensureVisible(boostPlus);
      await tester.pump();
      await tester.tap(boostPlus);
      await tester.pump();
      await waitUntil(
        tester,
        () => (engine.tracks.volumeBoost - 1.1).abs() < .001,
      );
      await tester.pump();
      expect(find.text('1.10x'), findsOneWidget);
      await dismissPopover();
      expect(audioPopover, findsNothing);
      expect(find.text('自动选择'), findsNothing);

      // Subtitles popover: primary/secondary tabs, collapsed lists and settings.
      await openPopover('ios-player-subtitles');
      final subtitlesPopover = find.byKey(
        const ValueKey('ios-player-popover-subtitles'),
      );
      expect(subtitlesPopover, findsOneWidget);
      final subtitleSize = tester.getSize(subtitlesPopover);
      expect(subtitleSize.width, lessThanOrEqualTo(292));
      expect(subtitleSize.height, lessThanOrEqualTo(360));
      expect(find.text('关闭字幕'), findsOneWidget);
      expect(find.text('内封字幕 (2)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-player-subtitle-track-3')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-embedded-toggle')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-secondary')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-track-5')),
      );
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.secondarySubtitleId == 5);
      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-primary')),
      );
      await tester.pump();
      final externalRow = find.byKey(
        const ValueKey('ios-player-subtitle-external-4'),
      );
      await tester.ensureVisible(externalRow);
      await tester.pump();
      await tester.tap(externalRow);
      await tester.pump();
      await waitUntil(tester, () => engine.tracks.subtitleId == 4);

      await tester.tap(
        find.byKey(const ValueKey('ios-player-subtitle-settings-toggle')),
      );
      await tester.pump();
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
      final scalePlus = find.byKey(
        const ValueKey('ios-player-subtitle-scale-plus'),
      );
      await tester.ensureVisible(scalePlus);
      await tester.pump();
      await tester.tap(scalePlus);
      await tester.pump();
      await waitUntil(
        tester,
        () => (session.timing.subtitleScale - 1.05).abs() < .001,
      );
      await tester.pump();
      expect(find.text('1.05x'), findsOneWidget);
      final scaleReset = find.byKey(
        const ValueKey('ios-player-subtitle-scale-reset'),
      );
      await tester.ensureVisible(scaleReset);
      await tester.pump();
      await tester.tap(scaleReset);
      await tester.pump();
      await waitUntil(
        tester,
        () => (session.timing.subtitleScale - 1).abs() < .001,
      );
      final positionMinus = find.byKey(
        const ValueKey('ios-player-subtitle-position-minus'),
      );
      await tester.ensureVisible(positionMinus);
      await tester.pump();
      await tester.tap(positionMinus);
      await tester.pump();
      await waitUntil(tester, () => session.timing.subtitlePosition == 95);
      await tester.pump();
      expect(find.text('95%'), findsOneWidget);
      final positionReset = find.byKey(
        const ValueKey('ios-player-subtitle-position-reset'),
      );
      await tester.ensureVisible(positionReset);
      await tester.pump();
      await tester.tap(positionReset);
      await tester.pump();
      await waitUntil(tester, () => session.timing.subtitlePosition == 100);
      final styleRow = find.byKey(const ValueKey('ios-player-subtitle-style'));
      await tester.ensureVisible(styleRow);
      await tester.pump();
      await tester.tap(styleRow);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-subtitle-style-sheet')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-subtitle-style-color-yellow')),
      );
      await tester.pump();
      await waitUntil(
        tester,
        () =>
            engine.subtitleStyle.colorPreset == VideoSubtitleColorPreset.yellow,
      );
      final styleBold = find.byKey(const ValueKey('ios-subtitle-style-bold'));
      await tester.ensureVisible(styleBold);
      await tester.pump();
      await tester.tap(styleBold);
      await tester.pump();
      await waitUntil(tester, () => engine.subtitleStyle.bold);
      final borderPlus = find.byKey(
        const ValueKey('ios-subtitle-style-border-plus'),
      );
      await tester.ensureVisible(borderPlus);
      await tester.pump();
      await tester.tap(borderPlus);
      await tester.pump();
      await waitUntil(
        tester,
        () => (engine.subtitleStyle.borderSize - 3.5).abs() < .001,
      );
      final backgroundPlus = find.byKey(
        const ValueKey('ios-subtitle-style-background-plus'),
      );
      await tester.ensureVisible(backgroundPlus);
      await tester.pump();
      await tester.tap(backgroundPlus);
      await tester.pump();
      await waitUntil(
        tester,
        () => (engine.subtitleStyle.backgroundOpacity - .05).abs() < .001,
      );
      final styleReset = find.byKey(const ValueKey('ios-subtitle-style-reset'));
      await tester.ensureVisible(styleReset);
      await tester.pump();
      await tester.tap(styleReset);
      await tester.pump();
      await waitUntil(
        tester,
        () => engine.subtitleStyle == VideoSubtitleStyle.standard,
      );
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-subtitle-style-sheet')),
        findsNothing,
      );
      await dismissPopover();
      expect(subtitlesPopover, findsNothing);
      // Player timing and audio changes are session-only on iOS.
      await tester.runAsync(() async {
        final saved = PlayerPreferencesRepository(sources.database);
        final timing = await saved.timing;
        expect(timing.audioDelay, 0);
        expect(timing.subtitleDelay, 0);
        expect(timing.subtitleScale, 1);
        expect(timing.subtitlePosition, 100);
        expect(await saved.number('videoVolumeBoost', 1), 1);
      });

      // Settings popover: quality and stats are collapsed into the gear.
      await openPopover('ios-player-settings');
      final settingsPopover = find.byKey(
        const ValueKey('ios-player-popover-settings'),
      );
      expect(settingsPopover, findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-player-settings-quality')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-player-settings-stats')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-player-quality-1080-5800000')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('ios-player-settings-info')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ios-player-settings-info')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-playback-info-sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-playback-info-title')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-playback-info-sheet')),
        findsNothing,
      );
      final abLoop = find.byKey(const ValueKey('ios-player-settings-ab-loop'));
      await tester.ensureVisible(abLoop);
      await tester.pump();
      await tester.tap(abLoop);
      await tester.pump();
      await waitUntil(tester, () => engine.abStart != null);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('ios-player-settings-ab-clear')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-player-settings-ab-clear')),
      );
      await tester.pump();
      await waitUntil(tester, () => engine.abStart == null);
      final frameForward = find.byKey(
        const ValueKey('ios-player-settings-frame-forward'),
      );
      await tester.ensureVisible(frameForward);
      await tester.pump();
      await tester.tap(frameForward);
      await tester.pump();
      await waitUntil(tester, () => engine.frameSteps.contains(false));
      engine.emit(playing: true);
      await tester.pump();
      await waitUntil(tester, () => session.clock.playing);
      await tester.tap(
        find.byKey(const ValueKey('ios-player-settings-quality')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('ios-player-quality-1080-5800000')),
      );
      await tester.pump();
      await waitUntil(tester, () => session.quality.id == '1080-5800000');

      // Stats starts sampling only after the section is expanded.
      expect(engine.reads, 0);
      await tester.tap(find.byKey(const ValueKey('ios-player-settings-stats')));
      await tester.pump();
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
      await dismissPopover();
      expect(settingsPopover, findsNothing);
      final readsAfterClose = engine.reads;
      await tester.pump(const Duration(seconds: 2));
      expect(engine.reads, readsAfterClose);

      // Unknown values are placeholders, never zero, and no VO passes is
      // reported as unavailable rather than fabricated timings.
      engine.stats = const VideoPlaybackStats();
      await openPopover('ios-player-settings');
      await tester.tap(find.byKey(const ValueKey('ios-player-settings-stats')));
      await tester.pump();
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
      await dismissPopover();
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
    'iOS player landscape layout keeps controls and compact panels in safe area',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(852, 393);
      tester.view.padding = const FakeViewPadding(
        left: 62,
        right: 62,
        bottom: 21,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);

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
      expect(find.byKey(const ValueKey('ios-player-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-player-surface')), findsOneWidget);

      final back = tester.getRect(
        find.byKey(const ValueKey('ios-player-back')),
      );
      final lock = tester.getRect(
        find.byKey(const ValueKey('ios-player-lock')),
      );
      expect(back.left, greaterThanOrEqualTo(62));
      expect(lock.right, lessThanOrEqualTo(852 - 62));

      final speedButton = find.byKey(const ValueKey('ios-player-speed'));
      expect(tester.getRect(speedButton).bottom, lessThanOrEqualTo(393 - 21));
      await tester.tap(speedButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final speedPanel = find.byKey(const ValueKey('ios-player-popover-speed'));
      expect(speedPanel, findsOneWidget);
      final speedRect = tester.getRect(speedPanel);
      expect(speedRect.width, lessThanOrEqualTo(276));
      expect(speedRect.height, lessThanOrEqualTo(310));
      expect(speedRect.left, greaterThanOrEqualTo(0));
      expect(speedRect.right, lessThanOrEqualTo(852));
      expect(speedRect.top, greaterThanOrEqualTo(0));
      expect(speedRect.bottom, lessThanOrEqualTo(393 - 21));
      expect(tester.takeException(), isNull);
      final slowOption = find.byKey(const ValueKey('ios-player-speed-2.0'));
      await tester.ensureVisible(slowOption);
      await tester.pump();
      await tester.tap(slowOption);
      await tester.pump();
      await waitUntil(tester, () => (engine.clock.rate - 2).abs() < .001);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('ios-player-speed-current-value')),
            )
            .data,
        '2.00x',
      );
      await tester.tapAt(const Offset(500, 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(speedPanel, findsNothing);

      await ensureControls(tester);
      final settingsButton = find.byKey(const ValueKey('ios-player-settings'));
      await tester.ensureVisible(settingsButton);
      await tester.pump();
      await tester.tap(settingsButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final settingsPopover = find.byKey(
        const ValueKey('ios-player-popover-settings'),
      );
      expect(settingsPopover, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-settings-stats')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('ios-player-stats-state')),
        findsOneWidget,
      );
      final settingsRect = tester.getRect(settingsPopover);
      expect(settingsRect.width, lessThanOrEqualTo(284));
      expect(settingsRect.height, lessThanOrEqualTo(310));
      expect(settingsRect.left, greaterThanOrEqualTo(0));
      expect(settingsRect.right, lessThanOrEqualTo(852));
      expect(settingsRect.top, greaterThanOrEqualTo(0));
      expect(settingsRect.bottom, lessThanOrEqualTo(393 - 21));
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(settingsPopover, findsNothing);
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

  testWidgets('iOS top bar opens chapter and display mode popovers', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    engine.chapterList = const [
      VideoChapter(index: 0, title: '片头', time: Duration.zero),
      VideoChapter(index: 1, title: '正片', time: Duration(seconds: 30)),
    ];

    await tester.pumpWidget(hostPage());
    await waitUntil(
      tester,
      () =>
          session.engine != null &&
          !session.loading &&
          session.precision.value.chapters.length == 2 &&
          find
              .byKey(const ValueKey('ios-player-surface'))
              .evaluate()
              .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await ensureControls(tester);
    expect(find.byKey(const ValueKey('ios-player-chapters')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-display')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-pip')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('ios-player-lock'))).left,
      lessThan(60),
    );

    await tester.tap(find.byKey(const ValueKey('ios-player-chapters')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      find.byKey(const ValueKey('ios-player-popover-chapters')),
      findsOneWidget,
    );
    expect(find.text('片头'), findsOneWidget);
    expect(find.text('00:00 - 00:30'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-player-chapter-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await waitUntil(
      tester,
      () => engine.clock.position == const Duration(seconds: 30),
    );
    expect(
      find.byKey(const ValueKey('ios-player-popover-chapters')),
      findsNothing,
    );

    await ensureControls(tester);
    await tester.tap(find.byKey(const ValueKey('ios-player-display')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsOneWidget,
    );
    expect(find.text('画面比例与显示模式'), findsOneWidget);
    expect(engine.displaySettings.aspectOverride, VideoAspectOverride.source);
    await tester.tap(
      find.byKey(const ValueKey('ios-player-display-aspect-sixteenByNine')),
    );
    await tester.pump();
    await waitUntil(
      tester,
      () =>
          engine.displaySettings.aspectOverride ==
          VideoAspectOverride.sixteenByNine,
    );
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsOneWidget,
    );
    final fill = find.byKey(const ValueKey('ios-player-display-crop-fill'));
    await tester.ensureVisible(fill);
    await tester.pump();
    await tester.tap(fill);
    await tester.pump();
    await waitUntil(
      tester,
      () => engine.displaySettings.cropMode == VideoCropMode.fill,
    );
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsOneWidget,
    );
    // Display adjustments stay with the current session instead of rewriting
    // the globally stored display defaults.
    await tester.runAsync(() async {
      final saved = await PlayerPreferencesRepository(sources.database)
          .displaySettings;
      expect(saved.aspectOverride, VideoAspectOverride.source);
      expect(saved.cropMode, VideoCropMode.none);
    });
    await tester.tapAt(const Offset(8, 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsNothing,
    );

    await ensureControls(tester);
    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitUntil(
      tester,
      () => coordinator.closeCalls == 1 && session.isClosed,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await cleanup(tester);
  });

  testWidgets('iOS player shows a buffering indicator while waiting for data', (
    tester,
  ) async {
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
    expect(find.byKey(const ValueKey('ios-player-buffering')), findsNothing);
    engine.emit(
      position: const Duration(seconds: 20),
      playing: true,
      buffering: true,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('ios-player-buffering')), findsOneWidget);
    expect(find.text('正在缓冲…'), findsOneWidget);
    engine.emit(buffering: false);
    await tester.pump();
    expect(find.byKey(const ValueKey('ios-player-buffering')), findsNothing);
    await ensureControls(tester);
    await closeViaBack(tester);
    await cleanup(tester);
  });

  testWidgets('iOS player retry hides the stale error while reopening', (
    tester,
  ) async {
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
    session.error = '播放失败';
    session.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('ios-player-error')), findsOneWidget);
    expect(coordinator.openCalls, 1);

    coordinator.openGate = Completer<void>();
    await tester.tap(find.byKey(const ValueKey('ios-player-retry')));
    await tester.pump();
    expect(coordinator.openCalls, 2);
    expect(find.byKey(const ValueKey('ios-player-error')), findsNothing);
    expect(find.byKey(const ValueKey('ios-player-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-retry')), findsNothing);

    coordinator.openGate!.complete();
    await waitUntil(
      tester,
      () =>
          session.error == null &&
          !session.loading &&
          find.byKey(const ValueKey('ios-player-error')).evaluate().isEmpty &&
          find.byKey(const ValueKey('ios-player-loading')).evaluate().isEmpty,
    );
    expect(find.byKey(const ValueKey('ios-player-loading')), findsNothing);
    await ensureControls(tester);
    await closeViaBack(tester);
    await cleanup(tester);
  });

  testWidgets(
    'iOS player shows -- KB/s during initial remote loading and failure',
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

      coordinator.openGate = Completer<void>();
      await tester.pumpWidget(
        hostPage(
          request: IosPlaybackRequest(
            identity: film,
            title: '远程电影',
            remoteMedia: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('ios-player-loading')), findsOneWidget);
      expect(speedOpacity(), 1);
      expect(find.text('-- KB/s'), findsOneWidget);

      coordinator.openError = const SourceFailure('连接失败');
      coordinator.openGate!.complete();
      await waitUntil(
        tester,
        () => find
            .byKey(const ValueKey('ios-player-error'))
            .evaluate()
            .isNotEmpty,
      );
      expect(speedOpacity(), 1);
      expect(find.text('-- KB/s'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-player-error-close')));
      await tester.pump();
      await waitUntil(tester, () => coordinator.closeCalls == 1);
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

  testWidgets(
    'iOS player shows session notices and restarts from the beginning',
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
      engine.emit(position: const Duration(seconds: 42), playing: true);
      await waitUntil(
        tester,
        () => session.clock.position == const Duration(seconds: 42),
      );
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final restart = find.byKey(const ValueKey('ios-player-restart'));
      await tester.ensureVisible(restart);
      await tester.pump();
      await tester.tap(restart);
      await tester.pump();
      await waitUntil(tester, () => engine.clock.position == Duration.zero);

      session.showNoticeError('服务端进度写回失败');
      await tester.pump();
      expect(find.byKey(const ValueKey('ios-player-notice')), findsOneWidget);
      expect(find.text('服务端进度写回失败'), findsOneWidget);
      session.clearNoticeError();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('ios-player-notice')), findsNothing);
      await closeViaBack(tester);
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS player skips an active intro marker and manages markers in a sheet',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final marker = PlaybackMarker(
        id: 'intro-marker',
        identity: film,
        kind: PlaybackMarkerKind.intro,
        title: '测试片头',
        start: const Duration(seconds: 10),
        end: const Duration(seconds: 30),
      );
      await tester.runAsync(() async {
        await PlayerPreferencesRepository(sources.database)
            .rememberMarkerSkipBehavior(VideoMarkerSkipBehavior.prompt);
        await PlaybackMarkerRepository(sources.database).save(marker);
      });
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
      engine.emit(position: const Duration(seconds: 15), playing: true);
      await waitUntil(
        tester,
        () => session.precision.value.activeSkipMarker?.id == marker.id,
        reason: 'intro marker did not become active',
      );
      await tester.pump();
      final skip = find.byKey(const ValueKey('ios-player-skip-marker'));
      expect(skip, findsOneWidget);
      expect(find.text('跳过片头'), findsOneWidget);
      await tester.tap(skip);
      await tester.pump();
      await waitUntil(
        tester,
        () => engine.clock.position == const Duration(seconds: 30),
        reason: 'skip did not seek past the intro',
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(skip, findsNothing);

      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-chapters')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final manage = find.byKey(const ValueKey('ios-player-markers-manage'));
      expect(manage, findsOneWidget);
      await tester.tap(manage);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('ios-markers-sheet')), findsOneWidget);
      expect(find.text('测试片头'), findsOneWidget);
      expect(find.byKey(ValueKey('ios-marker-${marker.id}')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-marker-add-bookmark')));
      await tester.pump();
      await waitUntil(
        tester,
        () => session.precision.value.markers.any(
          (item) =>
              item.kind == PlaybackMarkerKind.bookmark &&
              item.origin == PlaybackMarkerOrigin.manual,
        ),
        reason: 'bookmark was not added',
      );
      await tester.pump();
      expect(find.text('已添加书签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-markers-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('ios-markers-sheet')), findsNothing);
      await closeViaBack(tester);
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS subtitles popover searches and downloads an online subtitle',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      subtitleService.results = const [
        OnlineSubtitleResult(
          id: 'pod-1',
          provider: OnlineSubtitleProvider.podnapisi,
          fileId: 101,
          displayName: '测试电影.Podnapisi.zh.srt',
          language: 'zh-CN',
          downloads: 7,
        ),
      ];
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
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-subtitles')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await waitUntil(
        tester,
        () =>
            subtitleService.searchCalls > 0 &&
            session.onlineSubtitleResults.isNotEmpty,
      );
      await tester.pump();
      final toggle = find.byKey(
        const ValueKey('ios-player-online-subtitles-toggle'),
      );
      await tester.ensureVisible(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      final result = find.byKey(
        const ValueKey('ios-player-online-subtitle-pod-1'),
      );
      await tester.ensureVisible(result);
      await tester.pump();
      expect(find.text('测试电影.Podnapisi.zh.srt'), findsOneWidget);
      await tester.tap(result);
      await tester.pump();
      await waitUntil(
        tester,
        () =>
            session.downloadedOnlineSubtitlePaths.containsKey('pod-1') &&
            subtitleService.downloadCalls == 1,
        reason: 'online subtitle was not downloaded',
      );
      await tester.pump();
      expect(session.onlineSubtitleError, isNull);
      expect(engine.addedSubtitles, isNotEmpty);
      await tester.tapAt(const Offset(8, 250));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await closeViaBack(tester);
      await cleanup(tester);
    },
  );

  testWidgets(
    'iOS player saves screenshots to photos and adjusts the video equalizer',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saver = _FakeScreenshotSaver();
      await tester.pumpWidget(
        hostPage(
          overrides: [iosScreenshotSaverProvider.overrideWithValue(saver)],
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
      engine.emit(position: const Duration(seconds: 12), playing: true);
      await tester.pump();
      await waitUntil(tester, () => session.clock.playing);
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final screenshotRow = find.byKey(
        const ValueKey('ios-player-settings-screenshot'),
      );
      await tester.ensureVisible(screenshotRow);
      await tester.pump();
      await tester.tap(screenshotRow);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-screenshot-sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-screenshot-mode-subtitles')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ios-screenshot-mode-video')));
      await tester.pump();
      await waitUntil(
        tester,
        () => session.screenshotMode == VideoScreenshotMode.video,
      );
      await tester.tap(find.byKey(const ValueKey('ios-screenshot-capture')));
      await waitUntil(
        tester,
        () => saver.saved.isNotEmpty,
        reason: 'Screenshot should be delivered to the photo saver',
      );
      await waitUntil(
        tester,
        () => find.text('截图已保存到相册').evaluate().isNotEmpty,
        reason: 'Screenshot sheet should close and show the saved HUD',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-screenshot-sheet')), findsNothing);
      expect(find.text('截图已保存到相册'), findsOneWidget);
      expect(listEquals(saver.saved.single, _testPng), isTrue);
      expect(engine.screenshotModes.last, VideoScreenshotMode.video);
      await tester.runAsync(() async {
        final shots = Directory(p.join(sandbox.path, 'shots'));
        if (await shots.exists()) {
          expect(await shots.list().length, 0);
        }
        // Player screenshot mode is session-only on iOS.
        expect(
          await PlayerPreferencesRepository(sources.database).screenshotMode,
          VideoScreenshotMode.subtitles,
        );
      });

      // A failed photo save keeps the sheet open with a safe error message.
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.ensureVisible(screenshotRow);
      await tester.pump();
      await tester.tap(screenshotRow);
      await tester.pumpAndSettle();
      saver.fail = true;
      await tester.tap(find.byKey(const ValueKey('ios-screenshot-capture')));
      await waitUntil(
        tester,
        () => find
            .byKey(const ValueKey('ios-screenshot-error'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.textContaining('无法保存到相册'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-screenshot-sheet')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ios-screenshot-cancel')));
      await tester.pumpAndSettle();

      // Equalizer presets are available from the audio popover.
      await ensureControls(tester);
      await tester.tap(find.byKey(const ValueKey('ios-player-audio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final audioSettings = find.byKey(
        const ValueKey('ios-player-audio-settings-toggle'),
      );
      await tester.ensureVisible(audioSettings);
      await tester.pump();
      await tester.tap(audioSettings);
      await tester.pump();
      final equalizerToggle = find.byKey(
        const ValueKey('ios-player-audio-equalizer-toggle'),
      );
      await tester.ensureVisible(equalizerToggle);
      await tester.pump();
      await tester.tap(equalizerToggle);
      await tester.pump();
      final rock = find.byKey(
        const ValueKey('ios-player-audio-equalizer-rock'),
      );
      await tester.ensureVisible(rock);
      await tester.pump();
      await tester.tap(rock);
      await tester.pump();
      await waitUntil(
        tester,
        () =>
            engine.equalizerSettings.enabled &&
            engine.equalizerSettings.preset == VideoEqualizerPreset.rock,
      );
      expect(session.equalizerSettings.preset, VideoEqualizerPreset.rock);
      await tester.runAsync(() async {
        expect(
          await PlayerPreferencesRepository(sources.database).equalizerSettings,
          const VideoEqualizerSettings(),
        );
      });
      await tester.tapAt(const Offset(8, 250));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await closeViaBack(tester);
      await cleanup(tester);
    },
  );
}
