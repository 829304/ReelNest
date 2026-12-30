import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/online_subtitle_service.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/online_subtitle.dart';
import 'package:reelnest/features/playback/domain/video_display_settings.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_page.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/player/video_display_settings_engine.dart';
import 'package:reelnest/player/video_timeline.dart';
import 'package:reelnest/player/video_tracks.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

import '../test/support/fake_online_subtitle_settings.dart';
import '../test/support/fake_video_engine.dart';
import '../test/support/test_database.dart';

class _PreviewVideoEngine extends FakeVideoEngine
    implements VideoDisplayEngine {
  @override
  VideoDisplaySettings displaySettings = const VideoDisplaySettings();

  @override
  Future<void> setDisplaySettings(VideoDisplaySettings value) async {
    if (failControl) throw StateError('display command failed');
    displaySettings = value;
  }
}

class _EmptySubtitleService extends OnlineSubtitleService {
  @override
  Future<OnlineSubtitleSearch> search(
    OnlineSubtitleQuery query,
    OnlineSubtitleSettings settings,
    ScanCancellation cancellation,
  ) async => const OnlineSubtitleSearch([], []);
}

class _PreviewCoordinator implements IosPlaybackCoordinator {
  _PreviewCoordinator(this._session);

  final PlaybackSession _session;
  final _listenable = ValueNotifier<PlaybackSession?>(null);
  final _checkpoints = StreamController<MediaIdentity>.broadcast();

  @override
  PlaybackSession? get session => _listenable.value;

  @override
  ValueListenable<PlaybackSession?> get sessionListenable => _listenable;

  @override
  Stream<MediaIdentity> get checkpointChanges => _checkpoints.stream;

  void checkpoint(MediaIdentity id) => _checkpoints.add(id);

  @override
  Future<PlaybackSession> open(
    MediaIdentity identity, {
    Future<void> Function()? waitForSurface,
    Duration? startAt,
    PlaybackMediaSourceSelection? source,
  }) async {
    _listenable.value = _session;
    _session.waitForSurface = waitForSurface;
    await _session.open(identity, at: startAt, source: source);
    return _session;
  }

  @override
  Future<PlaybackSession?> close({bool discardProgress = false}) async {
    await _session.close(discardProgress: discardProgress);
    _listenable.value = null;
    return null;
  }

  Future<void> dispose() async {
    await _checkpoints.close();
    _listenable.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS player preview screenshots', (tester) async {
    final sandbox = await Directory.systemTemp.createTemp(
      'reelnest-ios-player-preview-',
    );
    await File(p.join(sandbox.path, 'Film.mkv'))
        .writeAsString('fake engine fixture');
    final sources = SourceRepository(
      database: memoryLibraryDatabase(),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      identityLookup: (_) async => 'ios-player-preview-volume',
    );
    final source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Test',
      location: sandbox.path,
      minimumFileSize: 0,
    );
    final film = (sourceId: source.id, localId: 'Film.mkv');
    await sources.database.customStatement(
      '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id)
         VALUES (?,?,?,?,1,1,'video',NULL)''',
      [source.id, film.localId, 'Film', 'movie'],
    );
    final engine = _PreviewVideoEngine()
      ..chapterList = const [
        VideoChapter(index: 0, title: 'Cold Open', time: Duration.zero),
        VideoChapter(
          index: 1,
          title: 'Main Story',
          time: Duration(seconds: 30),
        ),
      ]
      ..emitTracks(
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
          VideoTrack(id: 4, type: 'subtitle', title: '繁体中文', language: 'chi'),
        ],
        audioId: 1,
        subtitleId: 3,
      );
    final episodeItems = [
      for (var index = 0; index < 5; index++)
        IndexedMedia(
          identity: index == 0
              ? film
              : (sourceId: source.id, localId: 'Episode-${index + 1}.mkv'),
          title: const ['序幕', '初遇', '秘密', '旅程', '归途'][index],
          type: 'episode',
          bytes: 1024,
          modified: DateTime(2026, 1, 1),
          parentId: 'series-preview',
          seasonNumber: 1,
          episodeNumber: index + 1,
        ),
    ];
    late _PreviewCoordinator coordinator;
    final session = PlaybackSession(
      sources: sources,
      records: PlaybackRepository(sources.database),
      onlineSubtitleSettings: FakeOnlineSubtitleSettingsRepository(
        PlayerPreferencesRepository(sources.database),
      ),
      onlineSubtitleService: _EmptySubtitleService(),
      queueResolver: (_) async =>
          VideoQueue(sequence: episodeItems, items: episodeItems),
      onCheckpoint: (id) => coordinator.checkpoint(id),
      persistPlaybackAdjustments: false,
      createEngine: () => engine,
    );
    coordinator = _PreviewCoordinator(session);
    addTearDown(() async {
      if (!session.isClosed) await session.close();
      session.dispose();
      await coordinator.dispose();
      await sources.close();
      await sandbox.delete(recursive: true);
    });

    Future<void> waitFor(String stage, bool Function() ready) async {
      for (var i = 0; i < 400; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (ready()) return;
      }
      fail('Timed out at $stage');
    }

    Future<void> settle([int ms = 350]) async {
      await tester.pump();
      await Future<void>.delayed(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> shot(String name, {int holdMs = 1600}) async {
      // ignore: avoid_print
      print('IOS_SHOT:$name');
      await Future<void>.delayed(Duration(milliseconds: holdMs));
      await tester.pump();
    }

    Future<void> showPlayerControls() async {
      for (var i = 0; i < 3; i++) {
        final opacity = tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('ios-player-controls')),
            )
            .opacity;
        if (opacity == 1) return;
        final size = MediaQuery.of(
          tester.element(find.byKey(const ValueKey('ios-player-page'))),
        ).size;
        await tester.tapAt(Offset(size.width * .15, size.height * .45));
        await settle(500);
      }
    }

    Size playerSize() => MediaQuery.of(
      tester.element(find.byKey(const ValueKey('ios-player-page'))),
    ).size;

    // Keep the preview deterministic even if a previous run left the
    // simulator window rotated.
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await Future<void>.delayed(const Duration(milliseconds: 700));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: CupertinoApp(
          home: IosPlayerPage(
            request: IosPlaybackRequest(
              identity: film,
              title: '星际穿越',
              subtitle: '第1季 · 第2集',
            ),
            backend: coordinator,
          ),
        ),
      ),
    );
    await waitFor(
      'player surface',
      () =>
          session.engine != null &&
          !session.loading &&
          find
              .byKey(const ValueKey('ios-player-surface'))
              .evaluate()
              .isNotEmpty,
    );
    await settle(500);
    await session.seek(const Duration(seconds: 42));
    await waitFor(
      'initial position',
      () => find.text('00:42').evaluate().isNotEmpty,
    );
    expect(find.text('星际穿越'), findsOneWidget);
    expect(find.text('第1季 · 第2集'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-next')), findsOneWidget);
    await shot('ios-player-controls');

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 220));
    final hiddenControls = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('ios-player-controls')),
    );
    expect(hiddenControls.opacity, 0);
    await shot('ios-player-controls-hidden');

    await tester.tapAt(const Offset(60, 300));
    await tester.pump(const Duration(milliseconds: 380));
    await tester.tapAt(const Offset(320, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(320, 300));
    await tester.pump(const Duration(milliseconds: 140));
    await waitFor(
      'double tap seek',
      () => engine.clock.position == const Duration(seconds: 52),
    );
    await shot('ios-player-seek-hud', holdMs: 140);
    await settle(1300);

    await tester.dragFrom(const Offset(330, 320), const Offset(0, 140));
    await tester.pump();
    await waitFor(
      'volume hud',
      () => find.byKey(const ValueKey('ios-player-hud')).evaluate().isNotEmpty,
    );
    await shot('ios-player-volume-hud', holdMs: 140);
    await settle(1300);

    await tester.dragFrom(const Offset(60, 320), const Offset(0, 160));
    await tester.pump();
    expect(find.byKey(const ValueKey('ios-player-brightness')), findsOneWidget);
    await waitFor(
      'brightness hud',
      () => find.byKey(const ValueKey('ios-player-hud')).evaluate().isNotEmpty,
    );
    await shot('ios-player-brightness', holdMs: 140);
    await settle(1300);

    await tester.tapAt(const Offset(50, 300));
    await tester.pump(const Duration(milliseconds: 400));
    await waitFor(
      'controls visible',
      () =>
          tester
              .widget<AnimatedOpacity>(
                find.byKey(const ValueKey('ios-player-controls')),
              )
              .opacity ==
          1,
    );
    await tester.tap(find.byKey(const ValueKey('ios-player-lock')));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byKey(const ValueKey('ios-player-unlock')), findsOneWidget);
    await shot('ios-player-locked', holdMs: 600);
    await tester.tap(find.byKey(const ValueKey('ios-player-unlock')));
    await tester.pump(const Duration(milliseconds: 280));

    // Top-right chapters popover (anchored under the book button).
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-chapters')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-chapters')),
      findsOneWidget,
    );
    expect(find.text('Cold Open'), findsOneWidget);
    await shot('ios-player-chapters');
    await tester.tapAt(const Offset(8, 650));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-chapters')),
      findsNothing,
    );

    // Top-right display mode popover with real shared display settings.
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-display')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsOneWidget,
    );
    expect(find.text('画面比例与显示模式'), findsOneWidget);
    await shot('ios-player-display');
    await tester.tapAt(const Offset(8, 760));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsNothing,
    );

    // Bottom-left episode directory rail.
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-episodes')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-episode-rail')),
      findsOneWidget,
    );
    expect(find.text('第 1 集'), findsOneWidget);
    await shot('ios-player-episodes');
    await tester.tapAt(const Offset(200, 150));
    await settle(450);
    expect(find.byKey(const ValueKey('ios-player-episode-rail')), findsNothing);

    // Speed popover anchored above the bottom-left speed button.
    await showPlayerControls();
    final speedButton = find.byKey(const ValueKey('ios-player-speed'));
    await tester.ensureVisible(speedButton);
    await tester.pump();
    await tester.tap(speedButton);
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-speed')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('ios-player-speed-current-value')),
          )
          .data,
      '1.00x',
    );
    await shot('ios-player-speed');
    final fastOption = find.byKey(const ValueKey('ios-player-speed-1.5'));
    await tester.ensureVisible(fastOption);
    await tester.pump();
    await tester.tap(fastOption);
    await settle(350);
    await waitFor(
      'speed applied',
      () => (engine.clock.rate - 1.5).abs() < .001,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('ios-player-speed-current-value')),
          )
          .data,
      '1.50x',
    );
    await shot('ios-player-speed-selected', holdMs: 600);
    await tester.tapAt(const Offset(360, 300));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-speed')),
      findsNothing,
    );

    // Bottom-right audio popover.
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-audio')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-audio')),
      findsOneWidget,
    );
    expect(find.text('ENG · English · AAC'), findsOneWidget);
    await shot('ios-player-audio');
    final audioSettings = find.byKey(
      const ValueKey('ios-player-audio-settings-toggle'),
    );
    await tester.ensureVisible(audioSettings);
    await tester.pump();
    await tester.tap(audioSettings);
    await settle(350);
    expect(
      find.byKey(const ValueKey('ios-player-audio-delay-plus')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-player-audio-boost-plus')),
      findsOneWidget,
    );
    await shot('ios-player-audio-settings');
    await tester.tapAt(const Offset(20, 200));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-audio')),
      findsNothing,
    );

    // Bottom-right subtitles popover.
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-subtitles')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-subtitles')),
      findsOneWidget,
    );
    expect(find.text('关闭字幕'), findsOneWidget);
    expect(find.text('内封字幕 (2)'), findsOneWidget);
    await shot('ios-player-subtitles');
    await tester.tapAt(const Offset(20, 200));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-subtitles')),
      findsNothing,
    );

    // Bottom-right settings popover with expanded read-only stats.
    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-settings')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-settings')),
      findsOneWidget,
    );
    await shot('ios-player-settings');
    await tester.tap(find.byKey(const ValueKey('ios-player-settings-stats')));
    await settle(350);
    expect(
      find.byKey(const ValueKey('ios-player-stats-state')),
      findsOneWidget,
    );
    await shot('ios-player-stats-compact');
    await tester.tapAt(const Offset(20, 200));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-settings')),
      findsNothing,
    );

    // Rotate the real simulator window into landscape fullscreen playback.
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
    ]);
    await waitFor(
      'landscape orientation',
      () => playerSize().width > playerSize().height,
    );
    await settle(800);
    expect(find.byKey(const ValueKey('ios-player-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-surface')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-player-next')), findsOneWidget);
    await showPlayerControls();
    await shot('ios-player-landscape');

    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-episodes')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-episode-rail')),
      findsOneWidget,
    );
    await shot('ios-player-landscape-episodes');
    await tester.tapAt(const Offset(200, 120));
    await settle(450);
    expect(find.byKey(const ValueKey('ios-player-episode-rail')), findsNothing);

    await showPlayerControls();
    await tester.tap(find.byKey(const ValueKey('ios-player-display')));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsOneWidget,
    );
    final landscapeDisplayRect = tester.getRect(
      find.byKey(const ValueKey('ios-player-popover-display')),
    );
    expect(landscapeDisplayRect.left, greaterThanOrEqualTo(0));
    expect(landscapeDisplayRect.right, lessThanOrEqualTo(playerSize().width));
    expect(landscapeDisplayRect.bottom, lessThanOrEqualTo(playerSize().height));
    await shot('ios-player-landscape-display');
    await tester.tapAt(const Offset(60, 200));
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-popover-display')),
      findsNothing,
    );

    await showPlayerControls();
    final landscapeSpeedButton = find.byKey(const ValueKey('ios-player-speed'));
    await tester.ensureVisible(landscapeSpeedButton);
    await tester.pump();
    await tester.tap(landscapeSpeedButton);
    await settle(450);
    final landscapeSpeedPanel = find.byKey(
      const ValueKey('ios-player-popover-speed'),
    );
    expect(landscapeSpeedPanel, findsOneWidget);
    final landscapeSpeedSize = tester.getSize(landscapeSpeedPanel);
    expect(landscapeSpeedSize.width, lessThanOrEqualTo(276));
    expect(landscapeSpeedSize.height, lessThanOrEqualTo(310));
    await shot('ios-player-landscape-speed');
    await tester.tapAt(const Offset(500, 100));
    await settle(450);
    expect(landscapeSpeedPanel, findsNothing);

    await showPlayerControls();
    final landscapeSettingsButton = find.byKey(
      const ValueKey('ios-player-settings'),
    );
    await tester.ensureVisible(landscapeSettingsButton);
    await tester.pump();
    await tester.tap(landscapeSettingsButton);
    await settle(450);
    final landscapeSettingsPopover = find.byKey(
      const ValueKey('ios-player-popover-settings'),
    );
    expect(landscapeSettingsPopover, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-player-settings-stats')));
    await settle(350);
    final landscapeSettingsSize = tester.getSize(landscapeSettingsPopover);
    expect(landscapeSettingsSize.width, lessThanOrEqualTo(284));
    expect(landscapeSettingsSize.height, lessThanOrEqualTo(310));
    await shot('ios-player-landscape-stats');
    await tester.tapAt(const Offset(200, 300));
    await settle(450);
    expect(landscapeSettingsPopover, findsNothing);

    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await waitFor(
      'portrait orientation restored',
      () => playerSize().height > playerSize().width,
    );
    await settle(600);
    await showPlayerControls();

    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitFor('closed', () => session.isClosed);
    expect(engine.disposals, 1);
  });
}
