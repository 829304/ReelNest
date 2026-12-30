import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/domain/transient_playback_target.dart';
import 'package:reelnest/features/playback/presentation/player_playback_info.dart';
import 'package:reelnest/features/playback/presentation/player_visuals.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/player/video_playback_stats.dart';

import 'support/fake_video_engine.dart';
import 'support/test_directories.dart';
import 'support/transient_access_fixture.dart';
import 'support/test_database.dart';

void main() {
  useTransientAccessFixture();
  testWidgets('playback info binds, rebinds and disposes its stats sampler', (
    tester,
  ) async {
    final engines = <_StatsFakeVideoEngine>[];
    var nextFps = 24.0;
    Directory? sandbox;
    SourceRepository? sources;
    PlaybackSession? first;
    PlaybackSession? second;
    MediaSource? source;

    _StatsFakeVideoEngine createEngine() {
      final engine = _StatsFakeVideoEngine(
        VideoPlaybackStats(estimatedFps: nextFps),
      );
      nextFps = 60;
      engines.add(engine);
      return engine;
    }

    try {
      await tester.runAsync(() async {
        sandbox = await testTempRoot.createTemp(
          'reelnest-playback-info-stats-',
        );
        final repository = localMemorySources(volume: 'fixture-volume');
        sources = repository;
        final records = PlaybackRepository(repository.database);
        first = PlaybackSession(
          sources: repository,
          records: records,
          createEngine: createEngine,
        );
        second = PlaybackSession(
          sources: repository,
          records: records,
          createEngine: createEngine,
        );
        await File(p.join(sandbox!.path, 'First.mkv')).writeAsString('first');
        await File(p.join(sandbox!.path, 'Second.mkv')).writeAsString('second');
        source = await repository.add(
          kind: MediaSourceKind.localFolder,
          name: 'Test',
          location: sandbox!.path,
          minimumFileSize: 0,
        );
        await repository.scan(source!.id);
        await first!.open((sourceId: source!.id, localId: 'First.mkv'));
      });
      final firstSession = first!;
      final secondSession = second!;

      Widget subject(PlaybackSession session) => MaterialApp(
        home: PlayerPlaybackInfoOverlay(
          session: session,
          palette: const PlayerPalette(lightContent: true),
          onDismiss: () {},
        ),
      );

      await tester.pumpWidget(subject(firstSession));
      await tester.pump();
      expect(engines, hasLength(1));
      expect(engines.first.statsReads, 1);
      expect(find.text('24.00  FPS', findRichText: true), findsOneWidget);

      await tester.runAsync(
        () => secondSession.open((sourceId: source!.id, localId: 'Second.mkv')),
      );
      await tester.pumpWidget(subject(secondSession));
      await tester.pump();
      expect(engines, hasLength(2));
      expect(engines.last.statsReads, 1);
      expect(find.text('60.00  FPS', findRichText: true), findsOneWidget);

      await tester.tap(find.text('媒体信息'));
      await tester.pump();
      expect(find.text('视频编码'), findsOneWidget);
      expect(find.byKey(const ValueKey('player-realtime-stats')), findsNothing);
      await tester.tap(find.text('实时统计'));
      await tester.pump();
      expect(find.text('60.00  FPS', findRichText: true), findsOneWidget);
      expect(engines.last.statsReads, 1);
      await tester.pumpWidget(const SizedBox());
      final readsAfterClose = engines.last.statsReads;
      await tester.pump(const Duration(seconds: 2));
      expect(engines.last.statsReads, readsAfterClose);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        final firstSession = first;
        if (firstSession != null) {
          await firstSession.close(discardProgress: true);
          firstSession.dispose();
        }
        final secondSession = second;
        if (secondSession != null) {
          await secondSession.close(discardProgress: true);
          secondSession.dispose();
        }
        final repository = sources;
        if (repository != null) await repository.close();
        final directory = sandbox;
        if (directory == null) return;
        expect(p.isWithin(testTempRoot.path, directory.path), isTrue);
        expect(
          p.basename(directory.path),
          startsWith('reelnest-playback-info-stats-'),
        );
        await directory.delete(recursive: true);
      });
    }
  });

  testWidgets('playback info labels transient streams and files', (
    tester,
  ) async {
    Directory? sandbox;
    SourceRepository? sources;
    PlaybackSession? session;
    try {
      await tester.runAsync(() async {
        sandbox = await testTempRoot.createTemp('reelnest-transient-info-');
        final repository = localMemorySources();
        sources = repository;
        session = PlaybackSession(
          sources: repository,
          records: PlaybackRepository(repository.database),
          createEngine: FakeVideoEngine.new,
        );
        await session!.openTransient(
          TransientPlaybackTarget.stream('https://example.com/live.m3u8'),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPlaybackInfoOverlay(
            session: session!,
            palette: const PlayerPalette(lightContent: true),
            onDismiss: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('媒体信息'));
      await tester.pump();
      expect(find.text('网络串流'), findsOneWidget);
      expect(find.text('未知来源'), findsNothing);

      await tester.runAsync(() async {
        final file = File(p.join(sandbox!.path, 'Temporary.mkv'));
        await file.writeAsString('temporary');
        await session!.openTransient(TransientPlaybackTarget.file(file.path));
      });
      await tester.pump();
      expect(find.text('临时文件'), findsOneWidget);
      expect(find.text('网络串流'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        final current = session;
        if (current != null) {
          await current.close(discardProgress: true);
          current.dispose();
        }
        final repository = sources;
        if (repository != null) await repository.close();
        final directory = sandbox;
        if (directory == null) return;
        expect(p.isWithin(testTempRoot.path, directory.path), isTrue);
        expect(
          p.basename(directory.path),
          startsWith('reelnest-transient-info-'),
        );
        await directory.delete(recursive: true);
      });
    }
  });
}

class _StatsFakeVideoEngine extends FakeVideoEngine
    implements VideoStatsEngine {
  _StatsFakeVideoEngine(this.snapshot);

  final VideoPlaybackStats snapshot;
  int statsReads = 0;

  @override
  Future<VideoPlaybackStats> readPlaybackStats() async {
    statsReads++;
    return snapshot;
  }
}
