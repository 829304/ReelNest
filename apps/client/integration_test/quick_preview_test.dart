import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/features/playback/application/quick_preview_session.dart';
import 'package:reelnest/player/media_kit_video_engine.dart';

import '../test/support/track_video_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mpv quick preview plays a local sample muted from ten percent', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final sandbox = await Directory.systemTemp.createTemp(
      'reelnest-preview-native-',
    );
    final file = await createTrackVideoFixture(
      p.join(sandbox.path, 'Film.mkv'),
    );
    final engine = MediaKitVideoEngine();
    final session = QuickPreviewSession(
      identity: (sourceId: 'preview', localId: p.basename(file.path)),
      authorize: (_) async => false,
      resolve: (_, _) async =>
          (location: file.path, renew: null, release: null, duration: null),
      createEngine: () => engine,
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: session,
              builder: (_, _) => session.surface() ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await session.ready.timeout(const Duration(seconds: 30));
      await tester.pump();
      expect(session.error, isNull);
      expect(session.surface(), isNotNull);
      expect(engine.clock.playing, isTrue);
      expect(engine.clock.volume, 0);
      final expected = engine.clock.duration.inMilliseconds * .1;
      expect(expected, greaterThan(1500));
      expect(engine.clock.position.inMilliseconds, closeTo(expected, 1500));
      await session.close();
      await tester.pump();
      expect(session.surface(), isNull);
    } finally {
      await session.close();
      session.dispose();
      expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
      expect(p.basename(sandbox.path), startsWith('reelnest-preview-native-'));
      await sandbox.delete(recursive: true);
    }
  });
}
