import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/application/quick_preview_provider.dart';
import 'package:reelnest/features/playback/presentation/quick_preview_dialog.dart';
import 'package:reelnest/player/video_engine.dart';
import 'package:reelnest/ui/theme/app_theme.dart';

const _identity = (sourceId: 'preview-source', localId: 'Preview.mp4');
final _item = IndexedMedia(
  identity: _identity,
  title: 'Preview',
  type: 'movie',
  bytes: 1,
  modified: DateTime(2026),
);

void main() {
  testWidgets(
    'quick preview shows a muted ten-percent surface and Escape closes',
    (tester) async {
      final engine = _WidgetVideoEngine();
      final session = _session(engine);
      final launcher = _CaptureLauncher();
      final container = _container(session, launcher);
      addTearDown(() async {
        container.dispose();
        await session.close();
        session.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(body: QuickPreviewButton(item: _item)),
          ),
        ),
      );
      await session.ready;
      await tester.tap(find.byKey(const ValueKey('open-quick-preview')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        find.byKey(const ValueKey('quick-preview-surface')),
        findsOneWidget,
      );
      expect(engine.clock.volume, 0);
      expect(engine.clock.position, const Duration(seconds: 10));
      expect(engine.clock.playing, isTrue);
      expect(launcher.opened, isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(QuickPreviewDialog), findsNothing);
      await session.close();
      expect(engine.disposals, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('continue closes preview before launching the normal player', (
    tester,
  ) async {
    final engine = _WidgetVideoEngine();
    final session = _session(engine);
    final launcher = _CaptureLauncher();
    final container = _container(session, launcher);
    addTearDown(() async {
      container.dispose();
      await session.close();
      session.dispose();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: QuickPreviewButton(item: _item)),
        ),
      ),
    );
    await session.ready;
    await tester.tap(find.byKey(const ValueKey('open-quick-preview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('quick-preview-continue')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(launcher.opened, _identity);
    expect(engine.disposals, 1);
    expect(find.byType(QuickPreviewDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vault revocation immediately removes the preview and title', (
    tester,
  ) async {
    final session = _session(_WidgetVideoEngine());
    final container = _container(session, _CaptureLauncher());
    addTearDown(() async {
      container.dispose();
      await session.close();
      session.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(body: QuickPreviewButton(item: _item)),
        ),
      ),
    );
    await session.ready;
    await tester.tap(find.byKey(const ValueKey('open-quick-preview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('quick-preview-surface')), findsOneWidget);
    expect(find.text(_item.title), findsOneWidget);

    session.revoke();
    await tester.pump();
    expect(find.byKey(const ValueKey('quick-preview-surface')), findsNothing);
    expect(find.text(_item.title), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(QuickPreviewDialog), findsNothing);
  });
}

_WidgetPreviewSession _session(_WidgetVideoEngine engine) =>
    _WidgetPreviewSession(engine);

ProviderContainer _container(
  QuickPreviewSession session,
  PlaybackLauncher launcher,
) => ProviderContainer(
  overrides: [
    quickPreviewProvider(_identity).overrideWith((ref) => session),
    playbackLauncherProvider.overrideWithValue(launcher),
  ],
);

class _CaptureLauncher implements PlaybackLauncher {
  MediaIdentity? opened;

  @override
  Future<void> open(MediaIdentity identity) async => opened = identity;
}

// Session shutdown itself has dedicated unit coverage. This widget-test double
// keeps route animations inside FakeAsync from waiting on decoder teardown.
class _WidgetPreviewSession extends QuickPreviewSession {
  _WidgetPreviewSession(this.engine)
    : super(
        identity: _identity,
        authorize: (_) async => false,
        resolve: (_, _) async => (
          location: 'Preview.mp4',
          renew: null,
          release: null,
          duration: const Duration(seconds: 100),
        ),
        createEngine: () => engine,
      );

  final _WidgetVideoEngine engine;
  bool _closed = false;
  bool _revoked = false;

  @override
  bool get revoked => _revoked;

  void revoke() {
    _revoked = true;
    notifyListeners();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await engine.dispose();
  }
}

class _WidgetVideoEngine implements VideoEngine {
  VideoClock _clock = const VideoClock(duration: Duration(seconds: 100));
  int disposals = 0;

  @override
  VideoClock get clock => _clock;

  @override
  Stream<VideoClock> get changes => const Stream.empty();

  @override
  Future<void> open(String path, Duration start) async {
    _clock = VideoClock(
      position: start,
      duration: const Duration(seconds: 100),
    );
  }

  @override
  Future<void> pause() async => _copy(playing: false);

  @override
  Future<void> play() async => _copy(playing: true);

  @override
  Future<void> seek(Duration position) async => _copy(position: position);

  @override
  Future<void> setVolume(double volume) async => _copy(volume: volume);

  @override
  Future<void> setRate(double rate) async => _copy(rate: rate);

  @override
  Widget surface() => const ColoredBox(color: Color(0xFF101010));

  @override
  Future<void> dispose() async => disposals++;

  void _copy({
    Duration? position,
    bool? playing,
    double? volume,
    double? rate,
  }) {
    _clock = VideoClock(
      position: position ?? _clock.position,
      duration: _clock.duration,
      playing: playing ?? _clock.playing,
      completed: _clock.completed,
      volume: volume ?? _clock.volume,
      rate: rate ?? _clock.rate,
      networkBytesPerSecond: _clock.networkBytesPerSecond,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
