import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_sync_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/playback_audio_session.dart';

import 'support/emby_server_fixture.dart';
import 'support/fake_video_engine.dart';
import 'support/fixture_http_client.dart';
import 'support/memory_credential_store.dart';
import 'support/test_database.dart';

class _RecordingAudioSession extends PlaybackAudioSession {
  final calls = <bool>[];

  @override
  Future<void> setActive(bool active) async {
    calls.add(active);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EmbyServerFixture server;
  late EmbyClient client;
  late SourceRepository sources;
  late EmbyConnectionRepository connections;
  late EmbySyncRepository sync;
  late EmbyCacheRepository cache;
  late PlaybackRepository records;
  late MediaSource source;
  late Directory cacheDir;
  late _RecordingAudioSession audio;
  late IosPlaybackBackend backend;
  final engines = <FakeVideoEngine>[];
  final stores = <String, MemoryCredentialStore>{};

  MediaIdentity film() => (sourceId: source.id, localId: 'film');

  Future<void> waitUntil(
    bool Function() condition, {
    String reason = 'expected asynchronous event',
  }) async {
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) fail(reason);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    engines.clear();
    stores.clear();
    server = EmbyServerFixture();
    await server.start();
    client = EmbyClient(deviceId: 'backend-device', http: fixtureHttpClient());
    sources = memorySources();
    connections = EmbyConnectionRepository(
      sources: sources,
      client: Future.value(client),
      stores: (id) => stores.putIfAbsent(id, MemoryCredentialStore.new),
    );
    source = await connections.connect(
      server.address,
      'tester',
      'fixture-password',
    );
    server.catalog['movies'] = [
      {
        'Id': 'film',
        'Name': '后台音频测试',
        'Type': 'Movie',
        'RunTimeTicks': 1000000000,
        'MediaSources': [
          {'Id': 'media-film', 'Container': 'mkv'},
        ],
        'UserData': {'PlaybackPositionTicks': 0, 'Played': false},
      },
    ];
    sync = EmbySyncRepository(sources: sources, connections: connections);
    await sync.synchronize(source.id);
    cacheDir = await Directory.systemTemp.createTemp('reelnest-ios-backend-');
    cache = EmbyCacheRepository(
      sources: sources,
      connections: connections,
      cacheDirectory: () async => cacheDir,
    );
    records = PlaybackRepository(sources.database);
    audio = _RecordingAudioSession();
    backend = IosPlaybackBackend(
      sources: sources,
      records: records,
      connections: connections,
      cache: cache,
      createEngine: () {
        final engine = FakeVideoEngine();
        engines.add(engine);
        return engine;
      },
      audioSession: audio,
    );
  });

  tearDown(() async {
    await backend.dispose();
    await cache.dispose();
    connections.dispose();
    client.close();
    await sources.close();
    await server.close();
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
  });

  test(
    'PlaybackAudioSession forwards activation to the native channel',
    () async {
      const channel = MethodChannel('reelnest/playback_audio');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add('${call.method}:${call.arguments}');
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      const session = PlaybackAudioSession();
      await session.setActive(true);
      await session.setActive(false);
      expect(calls, ['setActive:true', 'setActive:false']);
    },
  );

  test('iOS backend keeps audio active in background and deactivates on pause, close', () async {
    await backend.open(film());
    final engine = engines.single;
    final session = backend.session!;
    await waitUntil(
      () => audio.calls.isNotEmpty && audio.calls.last == true,
      reason: 'Audio session should activate once playback is live',
    );
    expect(engine.clock.playing, isTrue);

    // Background entry saves progress without pausing so UIBackgroundModes
    // audio can keep sound going.
    engine.emit(position: const Duration(seconds: 12), playing: true);
    await waitUntil(
      () => session.clock.position == const Duration(seconds: 12),
    );
    backend.didChangeAppLifecycleState(AppLifecycleState.paused);
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    while (true) {
      final saved = await records.read(film());
      if (saved.position == const Duration(seconds: 12)) break;
      if (DateTime.now().isAfter(deadline)) {
        fail('Background entry did not commit progress');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(engine.clock.playing, isTrue);
    expect(session.isClosed, isFalse);
    expect(audio.calls.last, isTrue);

    await session.pause();
    await waitUntil(
      () => audio.calls.isNotEmpty && audio.calls.last == false,
      reason: 'Pausing should deactivate the audio session',
    );

    await session.toggle();
    await waitUntil(
      () => audio.calls.isNotEmpty && audio.calls.last == true,
      reason: 'Resuming should reactivate the audio session',
    );
    expect(engine.clock.playing, isTrue);

    expect(await backend.close(), isNull);
    await waitUntil(() => audio.calls.last == false);
    expect(backend.session, isNull);
    expect(engine.disposals, 1);
    expect(
      audio.calls.where((active) => active).length,
      greaterThanOrEqualTo(2),
    );
  });

  test(
    'iOS audio interruptions pause playback and resume only when allowed',
    () async {
      Future<void> sendAudioEvent(String method, Object? arguments) async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              'reelnest/playback_audio',
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, arguments),
              ),
              (_) {},
            );
      }

      await backend.open(film());
      final session = backend.session!;
      final engine = engines.single;
      await waitUntil(() => audio.calls.isNotEmpty && audio.calls.last == true);
      await sendAudioEvent('interruption', {
        'began': true,
        'shouldResume': true,
      });
      await waitUntil(
        () => !session.clock.playing && !engine.clock.playing,
        reason: 'Interruption should pause playback',
      );
      expect(session.error, isNull);
      await sendAudioEvent('interruption', {
        'began': false,
        'shouldResume': true,
      });
      await waitUntil(
        () => session.clock.playing && engine.clock.playing,
        reason: 'Interruption end with shouldResume should resume playback',
      );
      await sendAudioEvent('routeChange', {'reason': 'oldDeviceUnavailable'});
      await waitUntil(
        () => !session.clock.playing,
        reason: 'Route loss should pause playback',
      );
      await sendAudioEvent('interruption', {
        'began': false,
        'shouldResume': false,
      });
      expect(session.clock.playing, isFalse);
      await backend.close();
    },
  );

  test(
    'iOS backend restarts watched items at zero and honors explicit startAt',
    () async {
      await records.save(
        film(),
        position: const Duration(seconds: 95),
        duration: const Duration(seconds: 100),
      );
      var record = await records.read(film());
      expect(record.watched, isTrue);
      expect(record.position, const Duration(seconds: 95));

      await backend.open(film());
      expect(engines.single.openedAt, Duration.zero);
      expect(await backend.close(), isNull);

      await backend.open(film(), startAt: const Duration(seconds: 12));
      expect(engines.last.openedAt, const Duration(seconds: 12));
    },
  );
  test(
    'iOS backend seeks an active same item when explicit startAt is given',
    () async {
      await backend.open(film());
      final engine = engines.single;
      final session = backend.session!;
      engine.emit(position: const Duration(seconds: 48), playing: true);
      await waitUntil(
        () => session.clock.position == const Duration(seconds: 48),
      );
      await backend.open(film(), startAt: Duration.zero);
      expect(backend.session, same(session));
      expect(session.item!.identity, film());
      expect(engine.openedAt, Duration.zero);
      expect(engine.clock.position, Duration.zero);
      expect(session.clock.position, Duration.zero);
      expect(await backend.close(), isNull);
    },
  );

  test(
    'changing the selected media source reopens an active session',
    () async {
      await backend.open(film());
      final first = engines.single;
      await backend.open(
        film(),
        source: const PlaybackMediaSourceSelection(
          mediaSourceId: 'media-film-alt',
          container: 'mp4',
        ),
      );
      expect(engines, hasLength(2));
      expect(first.disposals, 1);
      expect(backend.session!.item!.remote!.mediaSourceId, 'media-film-alt');
      expect(
        Uri.parse(engines.last.openedPath!).queryParameters['MediaSourceId'],
        'media-film-alt',
      );
      expect(await backend.close(), isNull);
    },
  );
  test(
    'selected media source changes the playback resource and item metadata',
    () async {
      await backend.open(
        film(),
        source: const PlaybackMediaSourceSelection(
          mediaSourceId: 'media-film-alt',
          container: 'mp4',
          resolution: '1920x1080',
          videoCodec: 'h264',
          audioCodec: 'aac',
          bitrate: 5000000,
        ),
      );
      final session = backend.session!;
      final engine = engines.single;
      final resource = Uri.parse(engine.openedPath!);
      expect(resource.path, endsWith('/Videos/film/stream.mp4'));
      expect(resource.queryParameters['MediaSourceId'], 'media-film-alt');
      final remote = session.item!.remote!;
      expect(remote.mediaSourceId, 'media-film-alt');
      expect(remote.container, 'mp4');
      expect(remote.resolution, '1920x1080');
      expect(remote.videoCodec, 'h264');
      expect(remote.audioCodec, 'aac');
      expect(remote.bitrate, 5000000);
      expect(await backend.close(), isNull);
    },
  );
}
