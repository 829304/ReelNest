import 'dart:convert';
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
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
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
  database: LibraryDatabase(NativeDatabase.createInBackground(File(path))),
  adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
);

Future<void> startPlayer() async {
  await windowManager.ensureInitialized();
  final current = await WindowController.fromCurrentEngine();
  final args = jsonDecode(current.arguments) as Map<String, dynamic>;
  final prefix = args['testStorePrefix'] as String?;
  runApp(
    ProviderScope(
      overrides: [
        if (prefix != null)
          embyCredentialStoresProvider.overrideWithValue(
            (id) => SecureCredentialStore(key: '$prefix.$id'),
          ),
        sourceRepositoryProvider.overrideWithValue(
          repository(args['testDatabase'] as String),
        ),
      ],
      child: PlayerWindowApp(window: current, arguments: args),
    ),
  );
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
  void localTest(String name, WidgetTesterCallback body) =>
      testWidgets(name, body, skip: embyOnly);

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
              var done = false;
              final result = operation.whenComplete(() => done = true);
              final deadline = DateTime.now().add(const Duration(seconds: 45));
              while (!done && DateTime.now().isBefore(deadline)) {
                await tester.pump(const Duration(milliseconds: 50));
              }
              if (!done) fail('Timed out during $stage');
              await result;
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
            final child = await WindowController.create(
              WindowConfiguration(
                arguments: jsonEncode({
                  'type': 'player',
                  'sourceId': source.id,
                  'localId': imported.identity.localId,
                  'mainWindowId': mainWindow.windowId,
                  'testDatabase': databasePath,
                  'testStorePrefix': prefix,
                }),
              ),
            );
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
              try {
                await child
                    .invokeMethod('close')
                    .timeout(const Duration(seconds: 10));
              } catch (_) {
                // Native destruction may disconnect IPC before its reply.
              }
              for (var i = 0; i < 50; i++) {
                if (!(await WindowController.getAll()).any(
                  (w) => w.windowId == child.windowId,
                )) {
                  break;
                }
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              await mainWindow.setWindowMethodHandler(null);
            }
            expect(
              (await WindowController.getAll()).any(
                (w) => w.windowId == child.windowId,
              ),
              isFalse,
            );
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
        player = null;
        debugPrint('NATIVE_CLOSE child removed');
      }
      await windowManager.focus();
      await checkNavigation();
      debugPrint("NATIVE_CLOSE final main input verified");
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
