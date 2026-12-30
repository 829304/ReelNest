import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi' hide Size;

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' as win;

import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/app/window_close_request.dart';
import 'package:reelnest/app/bootstrap.dart' show handlePlaybackChange;
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/presentation/widgets/home_video_card.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/video_performance_settings.dart';
import 'package:reelnest/features/playback/presentation/player_window_app.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:window_manager/window_manager.dart';
import 'package:media_kit/media_kit.dart';
import 'package:reelnest/player/media_kit_video_engine.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/presentation/video_player_page.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/api/emby/emby_quality.dart';
import 'package:reelnest/features/sources/data/emby_sync_repository.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/platform/secure_credential_store.dart';
import 'package:reelnest/platform/emby_device.dart';

import '../test/support/video_fixture.dart';
import '../test/support/track_video_fixture.dart';
import '../test/support/emby_server_fixture.dart';

SourceRepository repository(String path) => SourceRepository(
  database: LibraryDatabase(
    NativeDatabase.createInBackground(File(path), setup: LibraryDatabase.setup),
  ),
  adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
);

Future<void> startPlayer() async {
  await windowManager.ensureInitialized();
  final current = await WindowController.fromCurrentEngine();
  final args = jsonDecode(current.arguments) as Map<String, dynamic>;
  final prefix = args['testStorePrefix'] as String?;
  PlayerWindowHost(
    current,
    (child) => ProviderScope(
      overrides: [
        if (prefix != null)
          embyCredentialStoresProvider.overrideWithValue(
            (id) => SecureCredentialStore(key: '$prefix.$id'),
          ),
        sourceRepositoryProvider.overrideWithValue(
          repository(args['testDatabase'] as String),
        ),
      ],
      child: child,
    ),
  ).start(args);
}

Future<Map<dynamic, dynamic>> ready(
  WindowController window, {
  int minimumPosition = 0,
}) async {
  Object? lastStatus;
  Object? lastError;
  for (var i = 0; i < 180; i++) {
    try {
      final status = await window
          .invokeMethod<Map>('status')
          .timeout(const Duration(seconds: 2));
      lastStatus = status;
      if (status?['error'] != null) {
        fail('Native player error: ${status!['error']}');
      }
      if (status?['loading'] == false &&
          (status?['durationMs'] as int? ?? 0) > 0 &&
          (status?['positionMs'] as int? ?? 0) >= minimumPosition) {
        return status!;
      }
    } catch (e) {
      if (e is TestFailure) rethrow;
      lastError = e;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  fail(
    'Native playback did not become ready: status=$lastStatus, error=$lastError',
  );
}

Future<String> _dartHeapSample() async {
  try {
    final info = await developer.Service.getInfo();
    final websocket = info.serverWebSocketUri;
    if (websocket == null) return 'dart_heap=NA';
    final socket = await WebSocket.connect(websocket.toString());
    final events = StreamIterator<dynamic>(socket);
    var requestId = 0;
    Future<Map<String, dynamic>> request(
      String method,
      Map<String, dynamic> params,
    ) async {
      final id = ++requestId;
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': method,
          'params': params,
          'id': id,
        }),
      );
      while (await events.moveNext()) {
        final message = jsonDecode(events.current as String);
        if (message is Map && message['id'] == id) {
          final result = message['result'];
          if (result is Map) return Map<String, dynamic>.from(result);
          throw StateError('Dart VM returned no result');
        }
      }
      throw StateError('Dart VM service closed');
    }

    try {
      final vm = await request('getVM', const {});
      final isolates = vm['isolates'];
      if (isolates is! List || isolates.isEmpty) return 'dart_heap=NA';
      final isolate = isolates.first;
      if (isolate is! Map || isolate['id'] is! String) return 'dart_heap=NA';
      final usage = await request('getMemoryUsage', {
        'isolateId': isolate['id'],
      });
      return 'dart_heap=${usage['heapUsage'] ?? -1} '
          'dart_capacity=${usage['heapCapacity'] ?? -1} '
          'dart_external=${usage['externalUsage'] ?? -1}';
    } finally {
      await events.cancel();
      await socket.close();
    }
  } catch (_) {
    return 'dart_heap=NA';
  }
}

Future<int?> nativeEngineCount() async {
  int? engines;
  if (Platform.isMacOS && const bool.fromEnvironment('REELNEST_ENGINE_PROBE')) {
    engines = await const MethodChannel('reelnest/engine_probe')
        .invokeMethod<int>('count');
    if (engines == null) throw StateError('Missing native engine sample');
  }
  return engines;
}

Future<void> logMemoryLifecycleSample(String stage) async {
  if (!const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE')) return;
  final windows = await WindowController.getAll();
  final dartHeap = await _dartHeapSample();
  final engines = await nativeEngineCount();
  debugPrint(
    'MEMORY_LIFECYCLE $stage rss=${ProcessInfo.currentRss} '
    'windows=${windows.length} engines=${engines ?? 'NA'} $dartHeap',
  );
  if (engines != null &&
      stage == 'final-idle' &&
      const int.fromEnvironment(
            'REELNEST_MEMORY_POST_IDLE_SECONDS',
            defaultValue: 16,
          ) >=
          8) {
    expect(engines, 1);
  }
}

class _IsolatedPlayer implements PlaybackLauncher {
  _IsolatedPlayer(this.database, this.prefix, this.main);
  final String database, prefix;
  final WindowController main;
  WindowController? child;

  @override
  Future<void> open(MediaIdentity identity) async {
    child = await DesktopPlaybackLauncher.openWindow({
      'type': 'player',
      'sourceId': identity.sourceId,
      'localId': identity.localId,
      'mainWindowId': main.windowId,
      'testDatabase': database,
      'testStorePrefix': prefix,
    });
  }

  Future<void> close({bool reuse = false}) async {
    final window = child;
    if (window == null) return;
    if (reuse && Platform.isMacOS) {
      expect(await window.invokeMethod('close', 'allowReuse'), true);
      final status = await window.invokeMethod<Map>('status');
      expect(status?['idle'], true);
      expect(status?['visible'], false);
      child = null;
      return;
    }
    try {
      await window.invokeMethod('close').timeout(const Duration(seconds: 10));
    } catch (_) {
      // Native destruction may disconnect IPC before its reply.
    }
    for (var i = 0; i < 50; i++) {
      if (!(await WindowController.getAll()).any(
        (w) => w.windowId == window.windowId,
      )) {
        child = null;
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('Player window did not close');
  }
}

Future<void> verifyMixedHome(
  WidgetTester tester,
  String database,
  String prefix,
  MediaIdentity remote,
  MediaIdentity local,
) async {
  final main = await WindowController.fromCurrentEngine();
  if (Platform.isMacOS) await main.show();
  tester.testTextInput.register();
  addTearDown(tester.testTextInput.unregister);
  await windowManager.setSize(const Size(1150, 800));
  final launcher = _IsolatedPlayer(database, prefix, main);
  Future<void> waitFor(bool Function() condition, String stage) async {
    for (var i = 0; i < 180; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (condition()) return;
    }
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .take(25)
        .toList();
    fail('Mixed home timed out at $stage: $labels');
  }

  final targets = [remote, local, remote];
  for (final (index, target) in targets.indexed) {
    final sources = repository(database);
    final records = PlaybackRepository(sources.database);
    final router = createRouter();
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        embyCredentialStoresProvider.overrideWithValue(
          (id) => SecureCredentialStore(key: '$prefix.$id'),
        ),
        playbackLauncherProvider.overrideWithValue(launcher),
      ],
    );
    var checkpoints = 0;
    final refreshes = <Set<String>>[];
    await main.setWindowMethodHandler((call) async {
      if (call.method == 'playbackChanged' ||
          call.method == 'playbackCheckpoint') {
        handlePlaybackChange(container, call);
        if (call.method == 'playbackChanged') {
          refreshes.add(
            Set<String>.from((call.arguments as Map)['sourceIds'] as List),
          );
        }
        if (call.method == 'playbackCheckpoint') {
          final payload = call.arguments as Map;
          if (payload['sourceId'] == target.sourceId &&
              payload['localId'] == target.localId) {
            checkpoints++;
          }
        }
      }
      return null;
    });
    try {
      final previous = await records.read(target);
      final other = target == local ? remote : local;
      final otherPosition = (await records.read(other)).position;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      final field = find.byKey(const ValueKey('home-search-field'));
      Future<void> enterQuery(String query) async {
        await waitFor(
          () => field.hitTestable().evaluate().isNotEmpty,
          'overview',
        );
        await tester.tap(field);
        await waitFor(() => tester.testTextInput.hasAnyClients, 'search focus');
        tester.testTextInput.enterText(query);
        await waitFor(
          () => tester.widget<TextField>(field).controller!.text == query,
          'search input',
        );
      }

      await enterQuery('Native');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      Finder row(MediaIdentity id) =>
          find.byKey(ValueKey('home-search-open-$id'));
      await waitFor(
        () =>
            row(local).evaluate().isNotEmpty &&
            row(remote).evaluate().isNotEmpty,
        'both sources',
      );
      await tester.tap(row(target));
      final play = find.descendant(
        of: find.byKey(const ValueKey('media-detail-actions')),
        matching: find.text('播放'),
      );
      await waitFor(() => play.hitTestable().evaluate().isNotEmpty, 'detail');
      await tester.tap(play);
      await waitFor(() => launcher.child != null, 'launch');
      final status = await ready(launcher.child!);
      expect(
        status['positionMs'],
        closeTo(previous.resumePosition.inMilliseconds, 2000),
      );
      await waitFor(() => checkpoints > 0, 'committed checkpoint');
      final stored = await records.read(target);
      expect(stored.position, greaterThan(previous.resumePosition));
      if (Platform.isMacOS) await main.show();
      await waitFor(
        () => container.read(playbackCheckpointProvider) == target,
        'visible checkpoint',
      );
      final detailProgress = find.text(
        '观看至 ${formatVideoTime(stored.position)}',
      );
      await waitFor(
        () => detailProgress.evaluate().isNotEmpty,
        'detail progress',
      );
      await ready(
        launcher.child!,
        minimumPosition: previous.position.inMilliseconds + 1250,
      );
      await launcher.close(reuse: true);
      await windowManager.focus();
      final saved = await records.read(target);
      expect(saved.position, greaterThan(previous.position));
      expect((await records.read(other)).position, otherPosition);
      final back = find.text('返回').hitTestable();
      await waitFor(() => back.evaluate().isNotEmpty, 'detail back button');
      await tester.tap(back.last);
      await waitFor(
        () => field.hitTestable().evaluate().isNotEmpty,
        'return to search',
      );
      expect(tester.widget<TextField>(field).controller!.text, 'Native');
      final editor = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editor.focusNode.hasFocus, isFalse);
      await enterQuery('');
      // Verify saved positions, even when rounding hides a small advance.
      for (final collection in [
        HomeCollection.recentlyPlayed,
        HomeCollection.continueWatching,
      ]) {
        await waitFor(() {
          final state = container.read(homeCollectionProvider(collection));
          return !state.loading &&
              state.items.any(
                (v) =>
                    v.item.identity == target &&
                    v.entry.record.position == saved.position,
              );
        }, collection.name);
      }
      final card = find.byWidgetPredicate(
        (widget) =>
            widget is HomeVideoCard &&
            widget.progress &&
            widget.video.item.identity == target,
      );
      final percent = '已看 ${(saved.progress * 100).round()}%';
      await waitFor(
        () => find
            .descendant(of: card, matching: find.textContaining(percent))
            .evaluate()
            .isNotEmpty,
        'overview progress',
      );
      if (index == targets.length - 1) {
        Future<Iterable<WindowController>> players() async =>
            (await WindowController.getAll()).where(
              (w) =>
                  w.arguments.isNotEmpty &&
                  jsonDecode(w.arguments)['type'] == 'player',
            );
        const cycles = int.fromEnvironment(
          'REELNEST_WINDOW_CYCLES',
          defaultValue: 3,
        );
        String? previousId;
        for (var cycle = 0; cycle < cycles; cycle++) {
          refreshes.clear();
          await launcher.open(local);
          await ready(launcher.child!);
          await waitFor(() => refreshes.isNotEmpty, 'initial local refresh');
          expect(refreshes.single, {local.sourceId});
          final childId = launcher.child!.windowId;
          if (Platform.isMacOS && previousId != null) {
            expect(childId, previousId);
          }
          previousId = childId;
          refreshes.clear();
          await DesktopPlaybackLauncher().open(remote);
          expect(refreshes.single, {local.sourceId, remote.sourceId});
          expect((await players()).single.windowId, childId);
          await ready(launcher.child!);
          await launcher.close(reuse: true);
          if (Platform.isMacOS) {
            expect((await players()).single.windowId, childId);
          } else {
            expect(await players(), isEmpty);
          }
          expect(refreshes, [
            {local.sourceId, remote.sourceId},
            {local.sourceId, remote.sourceId},
          ]);
          debugPrint('Mixed home cycle=$cycle rss=${ProcessInfo.currentRss}');
        }
        await windowManager.show();
        await windowManager.focus();
      }
      debugPrint(
        'Mixed home ${target == local ? "local" : "Emby"} resumed=${status["positionMs"]} saved=${saved.position.inMilliseconds}',
      );
    } finally {
      await launcher.close();
      await main.setWindowMethodHandler(null);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      container.dispose();
      await sources.close();
    }
  }
}

// Opt-in Profile run. Keep the sample outside the repository and only index
// a disposable copy so the user's library and playback history stay isolated.
Future<void> verifySustainedPlayback(WidgetTester tester, String path) async {
  await windowManager.ensureInitialized();
  final main = await WindowController.fromCurrentEngine();
  final sandbox = await Directory.systemTemp.createTemp('reelnest-sustained-');
  final database = p.join(sandbox.path, 'library.sqlite');
  final sources = repository(database);
  final container = ProviderContainer(
    overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
  );
  final launcher = _IsolatedPlayer(database, 'sustained', main);
  var checkpoints = 0;
  await main.setWindowMethodHandler((call) async {
    if (call.method == 'playbackCheckpoint') {
      checkpoints++;
      handlePlaybackChange(container, call);
    }
    return null;
  });
  try {
    final root = await Directory(p.join(sandbox.path, 'media')).create();
    final name = 'Sample${p.extension(path)}';
    await File(path).copy(p.join(root.path, name));
    final source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Sustained playback',
      location: root.path,
      minimumFileSize: 0,
    );
    await sources.scan(source.id);
    final film = (sourceId: source.id, localId: name);
    if (const bool.fromEnvironment('REELNEST_PLAY_LOW_BUFFER')) {
      await PlayerPreferencesRepository(sources.database)
          .rememberPerformanceSettings(
            const VideoPerformanceSettings(memoryBufferingEnabled: false),
          );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            final record = ref.watch(playbackRecordProvider(film)).value;
            return Text(
              '${record?.position.inSeconds}',
              textDirection: TextDirection.ltr,
            );
          },
        ),
      ),
    );
    await logMemoryLifecycleSample('sustained-baseline');
    await launcher.open(film);
    final player = launcher.child!;
    final initial = await ready(player, minimumPosition: 1000);
    const seconds = int.fromEnvironment(
      'REELNEST_PLAY_SECONDS',
      defaultValue: 150,
    );
    expect(seconds, greaterThanOrEqualTo(20));
    expect(initial['durationMs'], greaterThan((seconds + 5) * 1000));
    const hidePlayer = bool.fromEnvironment('REELNEST_HIDE_PLAYER');
    const hideBoth = bool.fromEnvironment('REELNEST_HIDE_BOTH');
    final restoreAt = hidePlayer ? seconds - 10 : 20;
    if (hidePlayer) {
      expect(seconds, greaterThanOrEqualTo(30));
      await player.hide();
      if (hideBoth) {
        await main.hide();
        expect(await windowManager.isVisible(), isFalse);
      } else {
        await windowManager.minimize();
        for (var i = 0; i < 40 && !await windowManager.isMinimized(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(await windowManager.isMinimized(), isTrue);
      }
    } else {
      await main.hide();
    }
    var last = initial['positionMs'] as int;
    var restored = false;
    if (const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE')) {
      await logMemoryLifecycleSample('sustained-before-fullscreen');
      final entered = await player.invokeMethod<bool>('memoryFullscreen', true);
      expect(entered, isTrue);
      await Future<void>.delayed(const Duration(seconds: 2));
      await logMemoryLifecycleSample('fullscreen');
      final exited = await player.invokeMethod<bool>('memoryFullscreen', false);
      expect(exited, isFalse);
      await logMemoryLifecycleSample('fullscreen-exit');
    }
    for (var elapsed = 5; elapsed <= seconds; elapsed += 5) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final status = await player
          .invokeMethod<Map>('status')
          .timeout(const Duration(seconds: 3));
      expect(status?['error'], isNull);
      expect(status?['playing'], true);
      final position = status!['positionMs'] as int;
      expect(position, greaterThan(last));
      if (hidePlayer) {
        expect(status['closing'], false);
        expect(position - last, greaterThan(3500));
      }
      last = position;
      debugPrint(
        'Sustained ms=$last checkpoints=$checkpoints rss=${ProcessInfo.currentRss}',
      );
      if (!restored && elapsed >= restoreAt) {
        expect(checkpoints, greaterThan(1));
        if (hidePlayer) {
          if (!hideBoth) await windowManager.restore();
          await player.show();
        }
        await main.show();
        restored = true;
        final records = PlaybackRepository(sources.database);
        var synced = false;
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          final saved = await records.read(film);
          synced =
              saved.position > Duration.zero &&
              find.text('${saved.position.inSeconds}').evaluate().isNotEmpty;
          if (synced) break;
        }
        expect(synced, isTrue, reason: 'Visible progress matches SQLite');
        debugPrint(
          'Sustained restored after ${elapsed}s hidePlayer=$hidePlayer',
        );
      }
    }
    expect(restored, isTrue);
    await launcher.close(reuse: true);
    await logMemoryLifecycleSample('sustained-closed');
    await Future<void>.delayed(const Duration(seconds: 16));
    expect(
      (await WindowController.getAll()).any(
        (w) => w.windowId == player.windowId,
      ),
      false,
    );
    await logMemoryLifecycleSample('sustained-idle');
  } finally {
    await launcher.close();
    await main.setWindowMethodHandler(null);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await sources.close();
    await sandbox.delete(recursive: true);
  }
}

// Run with flutter drive: flutter test's generated listener waits for a suite
// command in every engine, so it cannot boot a separate application window.
void main(List<String> entryArguments) {
  const embyOnly = bool.fromEnvironment('REELNEST_EMBY_ONLY');
  if (entryArguments.isNotEmpty && entryArguments.first == 'multi_window') {
    WidgetsFlutterBinding.ensureInitialized();
    startPlayer();
    return;
  }
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const sample = String.fromEnvironment('REELNEST_PLAY_SAMPLE');
  if (sample.isNotEmpty) {
    testWidgets(
      'sustained playback and main window restore',
      (tester) => verifySustainedPlayback(tester, sample),
    );
  }
  void localTest(String name, WidgetTesterCallback body) =>
      testWidgets(name, body, skip: embyOnly || sample.isNotEmpty);

  if (!const bool.fromEnvironment("REELNEST_CLOSE_ONLY")) {
    testWidgets(
      'native Emby connection persists isolated credentials and restores a session',
      (tester) async {
        await windowManager.ensureInitialized();
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        final fixture = EmbyServerFixture();
        await fixture.start();
        final sandbox = await Directory.systemTemp.createTemp(
          'reelnest-native-emby-',
        );
        final databasePath = p.join(sandbox.path, 'library.sqlite');
        var sources = repository(databasePath);
        final client = EmbyClient(
          deviceId: await embyDeviceIdentity(sources.database),
          deviceName: await embyDeviceName(),
        );
        final prefix =
            'io.github.user829304.reelnest.test.emby.${newEmbyIdentity()}';
        final keys = <String>{};
        SecureCredentialStore store(String id) {
          keys.add(id);
          return SecureCredentialStore(key: '$prefix.$id');
        }

        final connections = EmbyConnectionRepository(
          sources: sources,
          client: Future.value(client),
          stores: store,
        );
        try {
          final source = await connections.connect(
            fixture.address,
            'tester',
            'test password',
          );
          expect((await store(source.id).read()), contains('token-1'));
          if (Platform.isMacOS) {
            const channel = MethodChannel('reelnest/emby_device');
            final name = await channel.invokeMethod<String>('localizedName');
            expect(
              client.deviceName,
              name == null || name.trim().isEmpty ? 'Mac' : name,
            );
          }
          // Reopen the on-disk index as well as the session store. A warm
          // repository could hide missing source settings or a rotating ID.
          await sources.close();
          sources = repository(databasePath);
          expect(await embyDeviceIdentity(sources.database), client.deviceId);
          expect((await sources.source(source.id)).kind, MediaSourceKind.emby);
          final restored = EmbyConnectionRepository(
            sources: sources,
            client: Future.value(client),
            stores: store,
          );
          try {
            expect((await restored.session(source.id)).userId, 'user-1');
            fixture.validToken = 'expired';
            expect(await restored.libraries(source.id), hasLength(2));
            expect(fixture.loginCount, 2);
            debugPrint('Emby fixture: session restored and renewed');
            await restored.selectLibraries(
              source.id,
              all: false,
              selected: ['movies'],
            );
            expect(
              (await sources.source(source.id)).options.selectedEmbyLibraryIDs,
              ['movies'],
            );
            fixture.catalog['movies'] = [
              {
                'Id': 'native-movie',
                'Name': 'Native movie',
                'Type': 'Movie',
                'Overview': 'Local HTTP fixture',
                'ProductionYear': 2024,
                'ImageTags': {'Primary': 'fixture'},
                'RunTimeTicks': 240000000,
                'MediaSources': [
                  {
                    'Id': 'native-resource', 'Container': 'avi',
                    // Advertise a high bitrate so the planner offers a lower tier.
                    'MediaStreams': [
                      {
                        'Type': 'Video',
                        'Width': 3840,
                        'Height': 2160,
                        'BitRate': 40000000,
                      },
                    ],
                  },
                ],
                'UserData': {'PlaybackPositionTicks': 120000000},
              },
            ];
            final synchronizer = EmbySyncRepository(
              sources: sources,
              connections: restored,
            );
            expect(
              (await synchronizer.synchronize(source.id)).importedItems,
              1,
            );
            final imported = (await sources.browse(source.id)).items.single;
            expect(imported.remote!.externalId, 'native-movie');
            expect(imported.overview, 'Local HTTP fixture');
            expect(
              (await restored.artwork(source.id, imported.posterPath!)).take(4),
              [137, 80, 78, 71],
            );
            final video = await createVideoFixture(
              p.join(sandbox.path, 'remote.avi'),
            );
            final ranges = <String>[];
            fixture.detailHandler = (request) async {
              request.response.write(
                jsonEncode({
                  'Id': imported.remote!.externalId,
                  'People': [
                    {'Id': 'native-actor', 'Name': '测试演员', 'Type': 'Actor'},
                  ],
                  'BackdropImageTags': ['native-backdrop'],
                  'OfficialRating': 'PG-13',
                  'MediaSources': [
                    {
                      'Id': 'native-resource',
                      'MediaStreams': [
                        {
                          'Type': 'Video',
                          'Codec': 'mpeg4',
                          'Width': 3840,
                          'Height': 2160,
                          'BitRate': 40000000,
                        },
                        {
                          'Type': 'Subtitle',
                          'Index': 2,
                          'Codec': 'srt',
                          'Language': 'zho',
                          'DisplayTitle': '服务器中文字幕',
                        },
                      ],
                    },
                  ],
                }),
              );
              await request.response.close();
            };
            final details = EmbyDetailRepository(
              sources: sources,
              connections: restored,
            );
            final snapshot = await details.load(imported.identity);
            expect(snapshot.detail.cast.single.name, '测试演员');
            final browser = EmbyLibraryRepository(sources);
            final requestsBeforeBrowsing = fixture.requests.length;
            await browser.setWatchlist(imported.identity, true);
            final cachedBrowser = await browser.snapshot(source.id);
            debugPrint('Emby fixture: synchronized library and loaded details');
            expect(
              cachedBrowser.libraries.map((v) => v.id),
              contains('movies'),
            );
            final listed = cachedBrowser.scope((
              sourceId: source.id,
              section: EmbyVideoSection.watchlist,
              libraryId: null,
            ));
            expect(
              filterVideoLibrary(
                listed,
                const VideoLibrarySettings(search: 'csyy'),
                .9,
              ).single.item.identity,
              imported.identity,
            );
            expect(fixture.requests.length, requestsBeforeBrowsing);
            expect(snapshot.detail.technical.resolution, '3840x2160');
            expect(
              (await details.read(imported.identity))!.detail.contentRating,
              'PG-13',
            );
            final suffix = await createVideoFixture(
              p.join(sandbox.path, 'suffix.avi'),
              startSecond: 12,
            );
            var rejectTranscode = true;
            Completer<void>? interrupt;
            var cuts = 0;
            fixture.streamHandler = (request) async {
              final response = request.response;
              if (request.uri.path.contains('/Subtitles/')) {
                response.headers.contentType = ContentType(
                  'text',
                  'plain',
                  charset: 'utf-8',
                );
                response.write(
                  '1\n00:00:01,000 --> 00:00:23,000\nEmby subtitle fixture\n',
                );
                await response.close();
                return;
              }
              final transcode = request.uri.queryParameters.containsKey(
                'VideoBitrate',
              );
              if (transcode && rejectTranscode) {
                response.statusCode = 503;
                await response.close();
                return;
              }
              final stream = transcode ? suffix : video;
              final length = await stream.length();
              response.headers.contentType = ContentType('video', 'x-msvideo');
              response.headers.set('Accept-Ranges', 'bytes');
              var start = 0, end = length - 1;
              final range = request.headers.value(HttpHeaders.rangeHeader);
              if (range != null) {
                ranges.add(range);
                final match = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range);
                if (match != null) {
                  start = int.parse(match[1]!);
                  if (match[2]!.isNotEmpty) {
                    end = int.parse(match[2]!).clamp(start, length - 1);
                  }
                  if (start >= length) {
                    response.statusCode = 416;
                    await response.close();
                    return;
                  }
                  response.statusCode = 206;
                  response.headers.set(
                    'Content-Range',
                    'bytes $start-$end/$length',
                  );
                }
              }
              response.contentLength = end - start + 1;
              try {
                if (request.method != 'HEAD') {
                  final gate = interrupt;
                  final boundary = length ~/ 2;
                  // Allow the AVI index at the tail, but drop the stream
                  // halfway through the declared body, including retries.
                  if (gate != null &&
                      end >= boundary &&
                      start < length - 8192) {
                    final socket = await response.detachSocket();
                    try {
                      if (start < boundary) {
                        await socket.addStream(
                          stream.openRead(start, boundary),
                        );
                        await socket.flush();
                      }
                      await gate.future;
                      cuts++;
                    } finally {
                      socket.destroy();
                    }
                    return;
                  }
                  await response.addStream(stream.openRead(start, end + 1));
                }
                await response.close();
              } on SocketException {
                // mpv cancels an in-flight Range request when seeking/closing.
              } on HttpException {
                // The decoder may have enough bytes before the request completes.
              }
            };
            MediaKit.ensureInitialized();
            final session = PlaybackSession(
              sources: sources,
              records: PlaybackRepository(sources.database),
              emby: restored,
              createEngine: MediaKitVideoEngine.new,
            );
            try {
              await tester.pumpWidget(
                MaterialApp(
                  home: VideoPlayerPage(
                    identity: imported.identity,
                    session: session,
                    closeWindow: () async {},
                    setFullscreen: (_) async {},
                  ),
                ),
              );
              for (
                var n = 0;
                n < 300 && (session.loading || session.engine == null);
                n++
              ) {
                await tester.pump();
                await Future<void>.delayed(const Duration(milliseconds: 100));
                if (session.error != null) break;
              }
              expect(session.loading, isFalse);
              expect(session.error, isNull);
              expect(session.clock.duration.inSeconds, 24);
              debugPrint('Emby fixture: online playback ready');
              expect(session.clock.position.inSeconds, greaterThanOrEqualTo(6));
              await session.seek(const Duration(seconds: 14));
              final deadline = DateTime.now().add(const Duration(seconds: 5));
              while (session.clock.position.inSeconds < 13 &&
                  DateTime.now().isBefore(deadline)) {
                await tester.pump(const Duration(milliseconds: 100));
              }
              expect(
                session.clock.position.inSeconds,
                greaterThanOrEqualTo(13),
              );
              await session.toggle();
              await session.refreshServerSubtitles();
              expect(session.serverSubtitles.single.displayName, '服务器中文字幕');
              await session.selectServerSubtitle('native-resource:2');
              expect(session.subtitleError, isNull);
              final subtitlePath = session.serverSubtitlePaths.values.single;
              final subtitleTrack = session.engine!.tracks.subtitles
                  .singleWhere(
                    (track) =>
                        track.externalFilename != null &&
                        p.equals(track.externalFilename!, subtitlePath),
                  );
              expect(session.engine!.tracks.subtitleId, subtitleTrack.id);
              await session.selectSubtitle(null);
              expect(session.engine!.tracks.subtitleId, isNull);
              await session.selectServerSubtitle('native-resource:2');
              expect(session.engine!.tracks.subtitleId, subtitleTrack.id);
              await session.close();
              expect(await File(subtitlePath).parent.exists(), isFalse);
              await restored.setFavorite(imported.identity, true);
              expect(
                (await sources.media(imported.identity)).remote!.favorite,
                isTrue,
              );
              await restored.setFavorite(imported.identity, false);
              expect(
                (await sources.media(imported.identity)).remote!.favorite,
                isFalse,
              );
              expect(await restored.markPlayed([imported.identity], true), 0);
              expect(
                (await PlaybackRepository(sources.database)
                        .read(imported.identity))
                    .watched,
                isTrue,
              );
              final events = fixture.requests
                  .where((r) => r.uri.path.contains('/Sessions/Playing'))
                  .toList();
              expect(events.first.uri.path, endsWith('/Sessions/Playing'));
              expect(
                events.last.uri.path,
                endsWith('/Sessions/Playing/Stopped'),
              );
              expect(
                jsonDecode(events.last.body)['PositionTicks'],
                greaterThanOrEqualTo(130000000),
              );
              expect(
                events.map((r) => jsonDecode(r.body)['PlaySessionId']).toSet(),
                hasLength(1),
              );
              expect(ranges, isNotEmpty);
              expect(session.syncError, isNull);
              expect(
                (await PlaybackRepository(sources.database)
                        .read(imported.identity))
                    .position
                    .inSeconds,
                greaterThanOrEqualTo(13),
              );
            } finally {
              await session.close(discardProgress: true);
              await tester.pumpWidget(const SizedBox());
              session.dispose();
            }
            // Let each window produce its own frames. A forced pump can block
            // indefinitely while AppKit has occluded the main window.
            final binding = IntegrationTestWidgetsFlutterBinding.instance;
            final previousPolicy = binding.framePolicy;
            binding.framePolicy =
                LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
            addTearDown(() => binding.framePolicy = previousPolicy);
            // Actual mpv, simulated server: a 12-second suffix of the original AVI.
            final switching = PlaybackSession(
              sources: sources,
              records: PlaybackRepository(sources.database),
              emby: restored,
              createEngine: MediaKitVideoEngine.new,
            );
            Future<void> driveSwitch(
              String stage,
              Future<void> operation,
            ) async {
              debugPrint('Emby fixture: starting $stage');
              await operation.timeout(const Duration(seconds: 45));
              debugPrint('Emby fixture: finished $stage');
            }

            try {
              await driveSwitch('original', switching.open(imported.identity));
              expect(switching.error, isNull);
              if (switching.clock.playing) await switching.toggle();
              await switching.seek(const Duration(seconds: 12));
              final old = switching.engine;
              final tier = switching.qualityOptions.last;
              await driveSwitch('reject', switching.selectQuality(tier));
              expect(switching.engine, same(old));
              expect(switching.transitionMessage, isNotNull);
              expect(switching.clock.playing, isFalse);
              rejectTranscode = false;
              await driveSwitch('retry', switching.selectQuality(tier));
              expect(switching.quality.id, tier.id);
              expect(switching.clock.playing, isFalse);
              expect(
                switching.clock.position.inMilliseconds,
                closeTo(12000, 500),
              );
              expect(switching.clock.duration.inSeconds, 24);
              final request = fixture.requests.lastWhere(
                (r) => r.uri.queryParameters.containsKey('VideoBitrate'),
              );
              expect(
                request.uri.queryParameters['StartTimeTicks'],
                '120000000',
              );
              await switching.refreshServerSubtitles();
              await switching.selectServerSubtitle('native-resource:2');
              final selectedPath = switching.serverSubtitlePaths.values.single;
              await driveSwitch(
                'restore',
                switching.selectQuality(EmbyVideoQuality.source),
              );
              expect(switching.quality.original, isTrue);
              expect(switching.subtitleError, isNull);
              final restoredTracks = switching.engine!.tracks;
              expect(
                restoredTracks.subtitles
                    .singleWhere(
                      (track) => track.id == restoredTracks.subtitleId,
                    )
                    .externalFilename,
                selectedPath,
              );
              expect(switching.clock.playing, isFalse);
              expect(
                switching.clock.position.inMilliseconds,
                closeTo(12000, 500),
              );
              expect(
                fixture.requests
                    .where(
                      (r) => r.uri.path.endsWith('/Sessions/Playing/Stopped'),
                    )
                    .map((r) => jsonDecode(r.body)['PlaySessionId']),
                contains(request.uri.queryParameters['PlaySessionId']),
              );
              debugPrint(
                'Emby fixture: mpv rejected 503, retried suffix and restored original',
              );
            } finally {
              await switching.close(discardProgress: true);
              switching.dispose();
            }
            // The second engine must independently recover the session and
            // refresh it before decoding. Only test storage coordinates cross IPC.
            final mainWindow = await WindowController.fromCurrentEngine();
            final policyNotices = <String>[];
            final notices = <List<String>>[];
            await mainWindow.setWindowMethodHandler((call) async {
              if (call.method == 'remotePolicyChanged') {
                policyNotices.add(call.arguments as String);
              }
              if (call.method == 'playbackChanged') {
                notices.add(
                  List<String>.from(
                    (call.arguments as Map)['sourceIds'] as List,
                  ),
                );
              }
              return null;
            });
            final records = PlaybackRepository(sources.database);
            await records.save(
              imported.identity,
              position: const Duration(seconds: 12),
              duration: const Duration(seconds: 24),
            );
            final logins = fixture.loginCount;
            final beforeOpen = fixture.requests.length;
            fixture.validToken = 'expired';
            final launcher = _IsolatedPlayer(databasePath, prefix, mainWindow);
            await launcher.open(imported.identity);
            final child = launcher.child!;
            try {
              final status = await ready(child, minimumPosition: 7000);
              expect(status['playing'], isTrue);
              expect(status['durationMs'], inInclusiveRange(23000, 25000));
              expect(fixture.loginCount, logins + 1);
              expect((await restored.session(source.id)).userId, 'user-1');
              expect(fixture.loginCount, logins + 1);
              await ready(
                child,
                minimumPosition: (status['positionMs'] as int) + 500,
              );
            } finally {
              await launcher.close();
              await mainWindow.setWindowMethodHandler(null);
            }
            expect(policyNotices, contains(source.id));
            expect(notices.length, greaterThanOrEqualTo(2));
            expect(notices.every((ids) => ids.contains(source.id)), isTrue);
            final reports = fixture.requests
                .skip(beforeOpen)
                .where((r) => r.uri.path.contains('/Sessions/Playing'))
                .toList();
            expect(reports.first.uri.path, endsWith('/Sessions/Playing'));
            expect(
              reports.last.uri.path,
              endsWith('/Sessions/Playing/Stopped'),
            );
            final stopped =
                jsonDecode(reports.last.body)['PositionTicks'] as int;
            expect(stopped, greaterThanOrEqualTo(70000000));
            expect(
              (await records.read(imported.identity)).position.inMilliseconds,
              closeTo(stopped / 10000, 1000),
            );
            debugPrint(
              'Emby fixture: independent window renewed, resumed, reported and closed',
            );
            final cache = EmbyCacheRepository(
              sources: sources,
              connections: restored,
              cacheDirectory: () async =>
                  Directory(p.join(sandbox.path, 'cache')),
            );
            final offline = PlaybackSession(
              sources: sources,
              records: PlaybackRepository(sources.database),
              emby: restored,
              cache: cache,
              createEngine: MediaKitVideoEngine.new,
            );
            try {
              await cache.artwork(source.id, imported.posterPath!);
              await cache.enqueue(imported, EmbyVideoQuality.source);
              final task = cache.tasks.value[imported.identity]!;
              final deadline = DateTime.now().add(const Duration(seconds: 20));
              while (![
                    VideoCacheTaskState.complete,
                    VideoCacheTaskState.failed,
                  ].contains(task.state) &&
                  DateTime.now().isBefore(deadline)) {
                await tester.pump();
                await Future<void>.delayed(const Duration(milliseconds: 50));
              }
              await task.work;
              expect(
                task.state,
                VideoCacheTaskState.complete,
                reason: task.error,
              );
              expect(await cache.entries(), hasLength(1));
              final requestsBeforeOffline = fixture.requests.length;
              await cache.artwork(source.id, imported.posterPath!);
              await tester.pumpWidget(
                MaterialApp(
                  home: VideoPlayerPage(
                    identity: imported.identity,
                    session: offline,
                    closeWindow: () async {},
                    setFullscreen: (_) async {},
                  ),
                ),
              );
              for (
                var n = 0;
                n < 200 && (offline.loading || offline.engine == null);
                n++
              ) {
                await tester.pump();
                await Future<void>.delayed(const Duration(milliseconds: 50));
                if (offline.error != null) break;
              }
              expect(offline.error, isNull);
              expect(offline.loading, isFalse);
              expect(offline.filePath, isNotNull);
              expect(offline.sidecarSubtitles, hasLength(1));
              expect(offline.clock.duration.inSeconds, 24);
              debugPrint('Emby fixture: offline playback ready');
              await offline.refreshTracks();
              expect(fixture.requests.length, requestsBeforeOffline);
              await cache.maintenance(clear: true);
              expect(await cache.entries(), hasLength(1));
              await offline.close();
              await cache.maintenance(clear: true);
              expect(await cache.entries(), isEmpty);
            } finally {
              await offline.close(discardProgress: true);
              await tester.pumpWidget(const SizedBox());
              offline.dispose();
              await cache.dispose();
            }
            final folder = await Directory(p.join(sandbox.path, 'mixed'))
                .create();
            await video.copy(p.join(folder.path, 'Native.avi'));
            final local = await sources.add(
              kind: MediaSourceKind.localFolder,
              name: 'Local',
              location: folder.path,
              minimumFileSize: 0,
            );
            await sources.scan(local.id);
            final localFilm = (sourceId: local.id, localId: 'Native.avi');
            // The earlier mark-played scenario intentionally preserves watched.
            // Exercise the time label here with an unfinished movie.
            await records.markWatched(
              [imported.identity],
              false,
              publishTrakt: false,
            );
            for (final id in [localFilm, imported.identity]) {
              await records.save(
                id,
                position: Duration(seconds: id == localFilm ? 6 : 8),
                duration: const Duration(seconds: 24),
              );
            }
            await verifyMixedHome(
              tester,
              databasePath,
              prefix,
              imported.identity,
              localFilm,
            );
            await records.save(
              imported.identity,
              position: const Duration(seconds: 6),
              duration: const Duration(seconds: 24),
            );
            final interrupted = PlaybackSession(
              sources: sources,
              records: records,
              emby: restored,
              createEngine: MediaKitVideoEngine.new,
            );
            // This session has no widget. Its clock must advance even when
            // the main window is occluded and Flutter stops producing frames.
            final gate = interrupt = Completer<void>();
            try {
              await driveSwitch(
                'before disconnect',
                interrupted.open(imported.identity),
              );
              expect(interrupted.error, isNull);
              expect(interrupted.clock.playing, isTrue);
              gate.complete();
              for (
                var i = 0;
                i < 400 &&
                    interrupted.error == null &&
                    !interrupted.clock.completed;
                i++
              ) {
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              final position = interrupted.clock.position;
              debugPrint(
                'Disconnect cuts=$cuts position=$position duration=${interrupted.clock.duration} completed=${interrupted.clock.completed} error=${interrupted.error != null}',
              );
              expect(cuts, greaterThan(0));
              expect(interrupted.error, isNotNull);
              expect(interrupted.clock.completed, isFalse);
              expect(position.inSeconds, inInclusiveRange(6, 13));
              await interrupted.save();
              final saved = await records.read(imported.identity);
              expect(saved.position, position);
              expect(saved.watched, isFalse);
              interrupt = null;
              await driveSwitch(
                'after reconnect',
                interrupted.open(imported.identity),
              );
              expect(interrupted.error, isNull);
              expect(interrupted.clock.playing, isTrue);
              expect(
                interrupted.clock.position.inMilliseconds,
                closeTo(position.inMilliseconds, 1000),
              );
              for (
                var i = 0;
                i < 50 && interrupted.clock.position <= position;
                i++
              ) {
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              expect(interrupted.clock.position, greaterThan(position));
              await interrupted.save();
              expect((await records.read(imported.identity)).watched, isFalse);
              await interrupted.seek(const Duration(seconds: 22));
              for (var i = 0; i < 80 && !interrupted.clock.completed; i++) {
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              expect(interrupted.error, isNull);
              expect(interrupted.clock.completed, isTrue);
              await interrupted.close();
              expect((await records.read(imported.identity)).watched, isTrue);
            } finally {
              interrupt = null;
              if (!gate.isCompleted) gate.complete();
              await interrupted.close(discardProgress: true);
              interrupted.dispose();
            }
            // Reconnect and natural EOF take longer than the idle grace period.
            expect(
              (await WindowController.getAll()).where(
                (w) =>
                    w.arguments.isNotEmpty &&
                    jsonDecode(w.arguments)['type'] == 'player',
              ),
              isEmpty,
            );
            await sources.remove(local.id);
            await restored.remove(source.id);
            expect(await store(source.id).read(), isNull);
            expect(await sources.sources(), isEmpty);
          } finally {
            restored.dispose();
          }
        } finally {
          connections.dispose();
          client.close();
          for (final id in keys.toList()) {
            await store(id).clear();
          }
          await sources.close();
          await fixture.close();
          expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
          expect(p.basename(sandbox.path), startsWith('reelnest-native-emby-'));
          await sandbox.delete(recursive: true);
        }
      },
      skip: sample.isNotEmpty,
    );
    localTest('native mpv tracks switch, render with libass and load sidecars', (
      tester,
    ) async {
      await windowManager.ensureInitialized();
      const powerChannel = MethodChannel('reelnest/playback_sleep');
      await powerChannel.invokeMethod<void>('setActive', true);
      await powerChannel.invokeMethod<void>('setActive', false);
      await expectLater(
        powerChannel.invokeMethod<void>('setActive', 'invalid'),
        throwsA(isA<PlatformException>()),
      );
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-native-tracks-',
      );
      MediaKit.ensureInitialized();
      final player = Player(
        configuration: const PlayerConfiguration(
          title: 'Track smoke',
          libass: true,
        ),
      );
      final engine = MediaKitVideoEngine(player: player);
      try {
        final file = await createTrackVideoFixture(
          p.join(sandbox.path, 'Track.Sample.mkv'),
        );
        final sidecar = File(p.join(sandbox.path, 'Track.Sample.ja.srt'));
        await sidecar.writeAsString(
          '1\n00:00:00,000 --> 00:00:24,000\nSidecar subtitle\n',
        );
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: engine.surface())),
        );
        await engine.open(file.path, const Duration(seconds: 2));
        expect(engine.clock.playing, isFalse);
        for (
          var n = 0;
          n < 20 && engine.clock.position.inMilliseconds < 1900;
          n++
        ) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(
          engine.clock.position.inMilliseconds,
          inInclusiveRange(1900, 2100),
        );
        final preparedPosition = engine.clock.position;
        await tester.pump(const Duration(milliseconds: 300));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(engine.clock.playing, isFalse);
        expect(
          (engine.clock.position - preparedPosition).inMilliseconds.abs(),
          lessThan(150),
        );
        await engine.play();
        await engine.pause();
        await engine.refreshTracks();
        expect(
          engine.clock.duration.inMilliseconds,
          inInclusiveRange(23000, 25000),
        );
        expect(engine.tracks.audio, hasLength(2));
        expect(engine.tracks.subtitles.where((t) => !t.external), hasLength(2));
        expect(
          engine.tracks.subtitles.any(
            (t) =>
                t.external &&
                t.externalFilename != null &&
                p.equals(t.externalFilename!, sidecar.path),
          ),
          isTrue,
          reason:
              'Expected ${sidecar.path}; mpv tracks=${await (player.platform as NativePlayer).getProperty('track-list')}; sub-auto=${await (player.platform as NativePlayer).getProperty('sub-auto')}',
        );
        final native = player.platform as NativePlayer;
        await engine.setPitchCorrection(false);
        await engine.setRate(1.5);
        expect(double.parse(await native.getProperty('speed')), 1.5);
        expect(await native.getProperty('audio-pitch-correction'), 'no');
        await engine.setPitchCorrection(true);
        expect(await native.getProperty('audio-pitch-correction'), 'yes');
        await engine.setRate(1);
        final audio = engine.tracks.audio.firstWhere(
          (t) => t.language == 'jpn',
        );
        await engine.selectAudio(audio.id);
        expect(engine.tracks.audioId, audio.id);
        final english = engine.tracks.subtitles.firstWhere(
          (t) => !t.external && t.language == 'eng',
        );
        final chinese = engine.tracks.subtitles.firstWhere(
          (t) => !t.external && t.language == 'chi',
        );
        await engine.selectSubtitle(english.id);
        await engine.selectSecondarySubtitle(chinese.id);
        expect(engine.tracks.subtitleId, english.id);
        expect(engine.tracks.secondarySubtitleId, chinese.id);
        await engine.seek(const Duration(milliseconds: 2100));
        await engine.play();
        for (var i = 0; i < 20; i++) {
          if ((await native.getProperty('sub-text')).isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await engine.pause();
        expect(
          await native.getProperty('sub-text'),
          contains('English internal subtitle'),
          reason:
              'position=${await native.getProperty('time-pos')}; subtitle events=${await native.getProperty('sub-start')}/${await native.getProperty('sub-end')}',
        );
        final withoutSubtitles = await player.screenshot(format: null);
        final withSubtitles = await player.screenshot(
          format: null,
          includeLibassSubtitles: true,
        );
        expect(withSubtitles, isNotNull);
        expect(withoutSubtitles?.length, withSubtitles?.length);
        expect(
          listEquals(withoutSubtitles, withSubtitles),
          isFalse,
          reason: 'libass must draw subtitles into the decoded frame',
        );
        await engine.selectSubtitle(chinese.id);
        expect(engine.tracks.secondarySubtitleId, isNull);
        await engine.setSubtitleDelay(.2);
        expect(engine.tracks.subtitleDelay, closeTo(.2, .001));
        await engine.selectSubtitle(null);
        expect(engine.tracks.subtitleId, isNull);
        expect(await native.getProperty('sub-visibility'), 'no');
        final manual = File(p.join(sandbox.path, 'manual.srt'));
        await manual.writeAsString(
          '1\n00:00:00,000 --> 00:00:24,000\nManual subtitle\n',
        );
        await engine.addSubtitle(manual.path);
        expect(
          engine.tracks.subtitles.any(
            (t) =>
                t.id == engine.tracks.subtitleId &&
                t.externalFilename != null &&
                p.equals(t.externalFilename!, manual.path),
          ),
          isTrue,
        );
        await engine.enableAutoSubtitles();
        expect(engine.tracks.autoSubtitles, isTrue);
        await engine.setVolume(40);
        await engine.setVolumeBoost(1.5);
        expect(engine.clock.volume, closeTo(40, .1));
        expect(
          double.parse(await native.getProperty('volume')),
          closeTo(60, .1),
        );
        await engine.setAudioDevice('auto');
        expect(engine.tracks.audioDevice, 'auto');
        await expectLater(
          engine.addSubtitle(p.join(sandbox.path, 'missing.srt')),
          throwsStateError,
        );
        expect(engine.clock.error, isNull);
        final invalid = File(p.join(sandbox.path, 'invalid.srt'));
        await invalid.writeAsString('this is not a subtitle file');
        await expectLater(engine.addSubtitle(invalid.path), throwsStateError);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          engine.clock.error,
          isNull,
          reason: 'An invalid external subtitle must not poison video playback',
        );
        await engine.play();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(engine.clock.playing, isTrue);
        expect(engine.clock.warning, isNull);
        await engine.pause();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(engine.clock.warning, isNull);
      } finally {
        await engine.dispose();
        await tester.pumpWidget(const SizedBox());
        expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
        expect(p.basename(sandbox.path), startsWith('reelnest-native-tracks-'));
        await sandbox.delete(recursive: true);
      }
    });
    localTest('native EOF holds, advances, rejects corrupt next and closes', (
      tester,
    ) async {
      await windowManager.ensureInitialized();
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-native-queue-',
      );
      final root = Directory(p.join(sandbox.path, 'media'));
      final first = await createVideoFixture(
        p.join(root.path, 'Show.S01E01.avi'),
      );
      await first.copy(p.join(root.path, 'Show.S01E02.avi'));
      await File(p.join(root.path, 'Show.S01E03.avi'))
          .writeAsString('not a video');
      final sources = repository(p.join(sandbox.path, 'library.sqlite'));
      final records = PlaybackRepository(sources.database);
      final session = PlaybackSession(
        sources: sources,
        records: records,
        createEngine: MediaKitVideoEngine.new,
      );
      var closed = false;
      try {
        final source = await sources.add(
          kind: MediaSourceKind.localFolder,
          name: 'Queue smoke',
          location: root.path,
          minimumFileSize: 0,
        );
        await sources.scan(source.id);
        MediaIdentity id(int n) =>
            (sourceId: source.id, localId: 'Show.S01E0$n.avi');
        await tester.pumpWidget(
          MaterialApp(
            home: VideoPlayerPage(
              identity: id(1),
              session: session,
              closeWindow: () async {
                closed = true;
              },
              setFullscreen: (_) async {},
            ),
          ),
        );
        Future<void> waitFor(bool Function() predicate) async {
          for (var n = 0; n < 300 && !predicate(); n++) {
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          expect(
            predicate(),
            isTrue,
            reason:
                'identity=${session.item?.identity} loading=${session.loading} '
                'error=${session.error} transition=${session.transitionMessage} '
                'position=${session.clock.position} completed=${session.clock.completed}',
          );
        }

        await waitFor(
          () => !session.loading && session.clock.duration > Duration.zero,
        );
        expect(session.queue.items.length, 3);
        await session.setEndAction(VideoEndAction.holdLastFrame);
        await session.seek(const Duration(seconds: 22));
        await waitFor(() => session.clock.completed);
        await session.refreshQueue();
        expect(session.item!.identity, id(1));
        expect(session.engine, isNotNull);
        expect(session.error, isNull);
        expect((await records.read(id(1))).watched, isTrue);
        await session.setEndAction(VideoEndAction.nextEpisode);
        await session.seek(const Duration(seconds: 22));
        if (!session.clock.playing) await session.toggle();
        await waitFor(
          () => !session.loading && session.item?.identity == id(2),
        );
        expect(
          (await records.read(id(1))).position.inSeconds,
          inInclusiveRange(23, 25),
        );
        expect(session.queue.items.length, 2);
        final secondEngine = session.engine;
        await session.seek(const Duration(seconds: 22));
        await waitFor(
          () => !session.loading && session.transitionMessage != null,
        );
        expect(session.item!.identity, id(2));
        expect(session.engine, same(secondEngine));
        expect(session.error, isNull);
        await session.setEndAction(VideoEndAction.closeWindow);
        await session.seek(const Duration(seconds: 22));
        if (!session.clock.playing) await session.toggle();
        await waitFor(() => closed);
        expect(session.engine, isNull);
        expect((await records.read(id(2))).watched, isTrue);
      } finally {
        await session.close(discardProgress: true);
        await tester.pumpWidget(const SizedBox());
        session.dispose();
        await sources.close();
        expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
        expect(p.basename(sandbox.path), startsWith('reelnest-native-queue-'));
        await sandbox.delete(recursive: true);
      }
    });
  }
  localTest('native video window decodes, switches, saves and resumes', (
    tester,
  ) async {
    if (Platform.isMacOS) {
      // AppKit waits for a rendered frame during synchronous window resizes.
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      final policy = binding.framePolicy;
      binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
      addTearDown(() => binding.framePolicy = policy);
    }
    final propagatePointers = tester.binding.shouldPropagateDevicePointerEvents;
    tester.binding.shouldPropagateDevicePointerEvents = true;
    addTearDown(() {
      tester.binding.shouldPropagateDevicePointerEvents = propagatePointers;
    });
    await windowManager.ensureInitialized();
    final current = await WindowController.fromCurrentEngine();
    var clicks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => TextButton(
              key: const ValueKey("main-responsive"),
              onPressed: () => update(() => clicks++),
              child: Text("Main clicks: $clicks"),
            ),
          ),
        ),
      ),
    );
    final playbackNotices = <List<String>>[];
    SourceRepository? savedIndex;
    String? savedSourceId;
    Future<void> indexRefreshes = Future.value();
    if (const bool.fromEnvironment("REELNEST_CLOSE_WITH_SAVED_INDEX")) {
      savedIndex = SourceRepository(
        database: LibraryDatabase.open(),
        adapters: {},
      );
      savedSourceId = (await savedIndex.sources())
          .firstWhere((s) => s.kind == MediaSourceKind.emby)
          .id;
    }
    await current.setWindowMethodHandler((call) async {
      if (call.method == 'playbackChanged') {
        playbackNotices.add(
          List<String>.from((call.arguments as Map)['sourceIds'] as List),
        );
        if (savedSourceId != null) {
          indexRefreshes = indexRefreshes.then((_) async {
            final timer = Stopwatch()..start();
            final snapshot = await EmbyLibraryRepository(savedIndex!)
                .snapshot(savedSourceId!);
            expect(snapshot.entries, isNotEmpty);
            debugPrint(
              'SAVED_INDEX_REFRESH rows=${snapshot.entries.length} ms=${timer.elapsedMilliseconds}',
            );
          });
        }
      }
      return null;
    });
    final sandbox = await Directory.systemTemp.createTemp(
      'reelnest-native-playback-',
    );
    final sourceRoot = Directory(p.join(sandbox.path, 'media'));
    final file = await createVideoFixture(
      p.join(sourceRoot.path, 'ReelNest.Sample.avi'),
    );
    await file.copy(p.join(sourceRoot.path, 'Show.S01E01.avi'));
    final database = p.join(sandbox.path, 'library.sqlite');
    final sources = repository(database);
    final appContainer = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    WindowController? player;
    try {
      final source = await sources.add(
        kind: MediaSourceKind.localFolder,
        name: 'Smoke',
        location: sourceRoot.path,
        minimumFileSize: 0,
      );
      await sources.scan(source.id);
      final record = PlaybackRepository(sources.database);
      final film = (sourceId: source.id, localId: 'ReelNest.Sample.avi');
      await record.save(
        film,
        position: const Duration(seconds: 15),
        duration: const Duration(seconds: 24),
      );

      final payload = {
        'type': 'player',
        'sourceId': source.id,
        'localId': film.localId,
        'mainWindowId': current.windowId,
        'testDatabase': database,
      };
      player = await WindowController.create(
        WindowConfiguration(arguments: jsonEncode(payload)),
      );
      expect(
        find.byKey(const ValueKey("main-responsive"), skipOffstage: false),
        findsOneWidget,
        reason: "Main widget exists before opening",
      );
      var status = await ready(player, minimumPosition: 10000);
      expect(
        find.byKey(const ValueKey("main-responsive"), skipOffstage: false),
        findsOneWidget,
        reason: "Main widget exists during playback",
      );
      expect(status['durationMs'], inInclusiveRange(23000, 25000));
      expect(status['playing'], isTrue);
      final episode = (sourceId: source.id, localId: 'Show.S01E01.avi');
      await player
          .hide(); // Reuse must show the window before awaiting a frame.
      await player.invokeMethod('play', {
        ...payload,
        'localId': episode.localId,
      });
      status = await ready(player, minimumPosition: 1000);
      expect(status['error'], isNull);
      expect(
        (await record.read(film)).position.inMilliseconds,
        greaterThanOrEqualTo(10000),
      );
      try {
        await player.invokeMethod('close').timeout(const Duration(seconds: 10));
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(
        (await record.read(episode)).position.inMilliseconds,
        greaterThanOrEqualTo(1000),
      );
      expect(playbackNotices, isNotEmpty);
      expect(playbackNotices.every((ids) => ids.contains(source.id)), isTrue);
      expect(
        (await WindowController.getAll()).any(
          (w) => w.windowId == player!.windowId,
        ),
        isFalse,
      );
      player = null;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: appContainer,
          child: const ReelNestApp(),
        ),
      );
      Future<void> checkNavigation() async {
        // tester.tap bypasses the native WndProc. A real resize must reach the
        // main Flutter controller too, including after another engine exits.
        final before = tester.view.physicalSize;
        final size = await windowManager.getSize();
        final delta = size.width > 1150 ? -40.0 : 40.0;
        await windowManager.setSize(Size(size.width + delta, size.height));
        for (
          var attempt = 0;
          attempt < 20 && tester.view.physicalSize == before;
          attempt++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(
          tester.view.physicalSize,
          isNot(before),
          reason: 'Main native window messages must survive player destruction',
        );
        for (final tab in [
          ('设置', '/settings'),
          ('媒体源', '/sources'),
          ('仪表盘', '/health'),
          ('首页', '/'),
        ]) {
          final target = find.byKey(ValueKey('nav-${tab.$1}'));
          if (Platform.isWindows) {
            final mainHwnd = win.HWND(
              Pointer.fromAddress(await windowManager.getId()),
            );
            final viewHwnd = win.GetWindow(mainHwnd, win.GW_CHILD).value;
            expect(viewHwnd.isNull, isFalse);
            final point =
                tester.getCenter(target) * tester.view.devicePixelRatio;
            final position = win.LPARAM(
              point.dx.round() | (point.dy.round() << 16),
            );
            for (final message in [
              win.WM_MOUSEMOVE,
              win.WM_LBUTTONDOWN,
              win.WM_LBUTTONUP,
            ]) {
              expect(
                win.PostMessage(
                  viewHwnd,
                  message,
                  win.WPARAM(message == win.WM_LBUTTONDOWN ? 1 : 0),
                  position,
                ).value,
                isTrue,
              );
            }
          } else {
            await tester.tap(target);
          }
          for (var attempt = 0; attempt < 20; attempt++) {
            await tester.pump(const Duration(milliseconds: 50));
            if (appContainer
                    .read(routerProvider)
                    .routeInformationProvider
                    .value
                    .uri
                    .path ==
                tab.$2) {
              break;
            }
          }
          expect(
            appContainer
                .read(routerProvider)
                .routeInformationProvider
                .value
                .uri
                .path,
            tab.$2,
          );
        }
      }

      for (var cycle = 0; cycle < 3; cycle++) {
        debugPrint("NATIVE_CLOSE cycle: $cycle main input");
        await logMemoryLifecycleSample('cycle=$cycle-before-open');
        await windowManager.focus();
        await tester.pump();
        await checkNavigation();
        player = await WindowController.create(
          WindowConfiguration(arguments: jsonEncode(payload)),
        );
        final active = await ready(player, minimumPosition: 1000);
        expect(active["playing"], isTrue);
        if (Platform.isWindows) {
          // Resolve our sole player by class + PID. Foreground focus can be
          // denied by Windows or moved by the user while the test is running.
          final className = 'FLUTTER_MULTI_WINDOW_WIN32_WINDOW'.toNativeUtf16();
          final owner = calloc<Uint32>();
          try {
            win.HWND? hwnd;
            do {
              hwnd = win.FindWindowEx(
                null,
                hwnd,
                win.PCWSTR(className),
                null,
              ).value;
              expect(hwnd.isNull, isFalse, reason: 'Player HWND must exist');
              win.GetWindowThreadProcessId(hwnd, owner);
            } while (owner.value != pid);
            expect(owner.value, pid, reason: "Never close another application");
            final mainWindows = await WindowController.getAll();
            expect(mainWindows, hasLength(2));
            expect(
              win.PostMessage(
                hwnd,
                win.WM_CLOSE,
                const win.WPARAM(0),
                const win.LPARAM(0),
              ).value,
              isTrue,
            );
          } finally {
            calloc.free(owner);
            calloc.free(className);
          }
        } else {
          try {
            await player
                .invokeMethod("close")
                .timeout(const Duration(seconds: 10));
          } catch (_) {}
        }
        final childId = player.windowId;
        var removed = false;
        for (var wait = 0; wait < 100; wait++) {
          final windows = await WindowController.getAll().timeout(
            const Duration(seconds: 2),
          );
          if (!windows.any((w) => w.windowId == childId)) {
            removed = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(
          removed,
          isTrue,
          reason: "Caption-close must remove only the child",
        );
        await logMemoryLifecycleSample('cycle=$cycle-after-close');
        player = null;
        debugPrint('NATIVE_CLOSE child removed');
      }
      if (Platform.isMacOS &&
          !const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE')) {
        // Close on the first available channel, without awaiting a video frame.
        final opening = player = await WindowController.create(
          WindowConfiguration(arguments: jsonEncode(payload)),
        );
        final deadline = Stopwatch()..start();
        while (true) {
          try {
            await opening
                .invokeMethod<Map>('status')
                .timeout(const Duration(seconds: 1));
            break;
          } on WindowChannelException {
            if (deadline.elapsed >= const Duration(seconds: 10)) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        }
        expect(
          await requestChildWindowClose(
            request: () => opening.invokeMethod('close'),
            exists: () async => (await WindowController.getAll()).any(
              (window) => window.windowId == opening.windowId,
            ),
            budget: const Duration(seconds: 5),
          ),
          isTrue,
        );
        player = null;
        debugPrint('NATIVE_CLOSE early close verified');
      }
      await windowManager.focus();
      await checkNavigation();
      debugPrint("NATIVE_CLOSE final main input verified");
      if (const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE')) {
        const idleSeconds = int.fromEnvironment(
          'REELNEST_MEMORY_POST_IDLE_SECONDS',
          defaultValue: 16,
        );
        if (const bool.fromEnvironment('REELNEST_ENGINE_PROBE') &&
            idleSeconds >= 8) {
          await Future<void>.delayed(const Duration(seconds: 8));
          await logMemoryLifecycleSample('after-grace');
          await Future<void>.delayed(Duration(seconds: idleSeconds - 8));
        } else {
          await Future<void>.delayed(Duration(seconds: idleSeconds));
        }
        await logMemoryLifecycleSample('final-idle');
      }
      await indexRefreshes.timeout(const Duration(seconds: 60));
    } finally {
      tester.binding.shouldPropagateDevicePointerEvents = propagatePointers;
      if (player != null) {
        try {
          await player
              .invokeMethod('close')
              .timeout(const Duration(seconds: 10));
        } catch (_) {}
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await appContainer.read(embyOfflineProvider).dispose();
      await appContainer.read(embyCacheProvider).dispose();
      appContainer.dispose();
      await sources.close();
      expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
      await indexRefreshes.timeout(const Duration(seconds: 60));
      await savedIndex?.close();
      expect(p.basename(sandbox.path), startsWith('reelnest-native-playback-'));
      await sandbox.delete(recursive: true);
    }
  });
}
