import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/online_subtitle_service.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/online_subtitle.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_player_page.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

import '../test/support/fake_online_subtitle_settings.dart';
import '../test/support/fake_video_engine.dart';
import '../test/support/test_database.dart';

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
  }) async {
    _listenable.value = _session;
    _session.waitForSurface = waitForSurface;
    await _session.open(identity);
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
    final engine = FakeVideoEngine();
    late _PreviewCoordinator coordinator;
    final session = PlaybackSession(
      sources: sources,
      records: PlaybackRepository(sources.database),
      onlineSubtitleSettings: FakeOnlineSubtitleSettingsRepository(
        PlayerPreferencesRepository(sources.database),
      ),
      onlineSubtitleService: _EmptySubtitleService(),
      onCheckpoint: (id) => coordinator.checkpoint(id),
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
    expect(find.byKey(const ValueKey('ios-player-next')), findsNothing);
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

    // Playback speed panel: presets apply live to the player.
    final speedButton = find.byKey(const ValueKey('ios-player-speed'));
    await tester.ensureVisible(speedButton);
    await tester.pump();
    await tester.tap(speedButton);
    await settle(450);
    expect(
      find.byKey(const ValueKey('ios-player-panel-speed')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('ios-player-speed-current-value')),
          )
          .data,
      '1.0x',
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
      '1.5x',
    );
    await shot('ios-player-speed-selected', holdMs: 600);
    await tester.tap(find.byKey(const ValueKey('ios-player-panel-close')));
    await settle(450);

    await tester.tap(find.byKey(const ValueKey('ios-player-back')));
    await tester.pump();
    await waitFor('closed', () => session.isClosed);
    expect(engine.disposals, 1);
  });
}
