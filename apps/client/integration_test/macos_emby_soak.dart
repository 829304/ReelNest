// Isolated Release-only runner. Read credentials from a private stdin pipe.
// The signed resource stays in process. Never print errors containing URLs.
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/app/window_close_request.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/transient_playback_target.dart';
import 'package:reelnest/features/playback/presentation/player_window_app.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:window_manager/window_manager.dart';

import 'local_playback_test.dart' as local;

const foreground = bool.fromEnvironment('REELNEST_SOAK_FOREGROUND');
const seconds = int.fromEnvironment('REELNEST_SOAK_SECONDS', defaultValue: 600);
void report(String value) => stdout.writeln('U94 $value');
void require(bool condition, String reason) {
  if (!condition) {
    report('failed=$reason');
    throw StateError(reason);
  }
}

Future<void> child() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  final window = await WindowController.fromCurrentEngine();
  final args = jsonDecode(window.arguments) as Map<String, dynamic>;
  final main = WindowController.fromWindowId(args['mainWindowId'] as String);
  final url = await main.invokeMethod<String>('resource');
  final target = TransientPlaybackTarget.stream(url!);
  PlayerWindowHost(
    window,
    (page) => ProviderScope(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(
          local.repository(args['testDatabase'] as String),
        ),
      ],
      child: page,
    ),
  ).start({
    ...args,
    'sourceId': target.identity.sourceId,
    'localId': target.identity.localId,
    'transient': target.toJson(),
  });
}

Future<Map> status(WindowController player) async {
  final s = await player
      .invokeMethod<Map>('status')
      .timeout(const Duration(seconds: 5));
  require(s != null && s['error'] == null && s['closing'] == false, 'status');
  require(s!['volume'] == 0, 'mute');
  return s;
}

Future<void> fullscreen(WindowController player, bool value) async {
  await player
      .invokeMethod('memoryFullscreen', value)
      .timeout(const Duration(seconds: 8));
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if ((await status(player))['fullscreen'] == value) {
      await Future<void>.delayed(const Duration(seconds: 2));
      require(
        (await status(player))['fullscreen'] == value,
        'unstable-fullscreen',
      );
      report('fullscreen=$value');
      return;
    }
  }
  require(false, 'fullscreen');
}

Future<WindowController> openEpisode(
  EmbyClient api,
  EmbySession session,
  String libraryId,
  WindowController owner,
  String database, {
  required int minimumSeconds,
  required Stopwatch watch,
}) async {
  final page = await api.itemPage(
    session,
    parentId: libraryId,
    start: 0,
    limit: 60,
    episodesOnly: true,
  );
  final ep = page.items.firstWhere(
    (v) =>
        v.type == 'episode' &&
        ((v.data['RunTimeTicks'] as num?) ?? 0) > minimumSeconds * 10000000,
  );
  final source = ep.mediaSource;
  final resource = await api.preparePlayback(
    session,
    RemoteMediaMetadata(
      externalId: ep.id,
      mediaSourceId: source['Id'] as String?,
      container: (source['Container'] ?? ep.data['Container']) as String?,
    ),
  );
  return openStream(resource.uri, owner, database, watch);
}

Future<WindowController> openStream(
  Uri uri,
  WindowController owner,
  String database,
  Stopwatch watch, {
  bool loopbackFixture = false,
}) async {
  require(
    loopbackFixture
        ? uri == Uri.http('127.0.0.1:${uri.port}', '/bars.mp4')
        : uri.scheme == 'https',
    'stream origin',
  );
  var sent = false;
  await owner.setWindowMethodHandler((call) async {
    if (call.method == 'resource' && !sent) {
      sent = true;
      return uri.toString();
    }
    return null;
  });
  watch.start();
  return WindowController.create(
    WindowConfiguration(
      arguments: jsonEncode({
        'mainWindowId': owner.windowId,
        'testDatabase': database,
      }),
    ),
  );
}

Future<void> checkReturn(
  EmbyClient api,
  EmbySession session,
  String id,
  String database,
  void Function(String) sample,
) async {
  final owner = await WindowController.fromCurrentEngine();
  final repo = local.repository(database);
  try {
    await PlayerPreferencesRepository(repo.database)
        .rememberNumber('videoVolume', 0);
  } finally {
    await repo.close();
  }
  WindowController? player;
  try {
    final watch = Stopwatch();
    player = await openEpisode(
      api,
      session,
      id,
      owner,
      database,
      minimumSeconds: 60,
      watch: watch,
    );
    await local.ready(player, minimumPosition: 500);
    final first = await status(player);
    sample('playing openMs=${watch.elapsedMilliseconds}');
    await Future<void>.delayed(const Duration(seconds: 10));
    final last = await status(player);
    final delta = (last['positionMs'] as int) - (first['positionMs'] as int);
    sample('playingEnd deltaMs=$delta');
    require(delta >= 8000 && last['playing'] == true, 'progress');
  } finally {
    await owner.setWindowMethodHandler(null);
    if (player != null) {
      final childWindow = player;
      require(
        await requestChildWindowClose(
          request: () => childWindow.invokeMethod('close'),
          exists: () async => (await WindowController.getAll()).any(
            (w) => w.windowId == childWindow.windowId,
          ),
        ),
        'close',
      );
    }
  }
}

Future<void> soak() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  final owner = await WindowController.fromCurrentEngine();
  runApp(const ColoredBox(color: Color(0xff000000)));
  final root = await Directory.systemTemp.createTemp('u94-');
  final database = '${root.path}/test.sqlite';
  final api = EmbyClient(deviceId: 'ReelNest-U94', deviceName: 'ReelNest');
  WindowController? player;
  var stage = 'login';
  try {
    final repo = local.repository(database);
    try {
      await PlayerPreferencesRepository(repo.database)
          .rememberNumber('videoVolume', 0);
    } finally {
      await repo.close();
    }
    report('ready');
    final session = await api.authenticate(
      stdin.readLineSync()!,
      stdin.readLineSync()!,
      stdin.readLineSync()!,
    );
    stage = 'episode';
    final library = (await api.libraries(session))
        .firstWhere((item) => item.collectionType == 'tvshows');
    final watch = Stopwatch();
    stage = 'open';
    player = await openEpisode(
      api,
      session,
      library.id,
      owner,
      database,
      minimumSeconds: seconds + 60,
      watch: watch,
    );
    final start = await local.ready(player, minimumPosition: 500);
    report(
      'openMs=${watch.elapsedMilliseconds} durationMs=${start["durationMs"]}',
    );
    await status(player);
    stage = 'enter';
    await fullscreen(player, true);
    if (!foreground) await fullscreen(player, false);
    stage = 'soak';
    await owner.hide();
    if (!foreground) await player.hide();
    final baseline = await status(player);
    var previous = baseline['positionMs'] as int;
    var lastMs = 0, unfocused = 0;
    final bufferStart = baseline['bufferStarts'] as int;
    final first = previous;
    var stalls = 0, buffering = 0;
    watch.reset();
    while (watch.elapsed.inSeconds < seconds) {
      await Future<void>.delayed(const Duration(seconds: foreground ? 1 : 5));
      final poll = watch.elapsedMilliseconds;
      final s = await status(player);
      final pos = s['positionMs'] as int;
      final now = watch.elapsedMilliseconds;
      if (foreground) {
        require(s['fullscreen'] == true, 'left-fullscreen');
        if (s['focused'] != true) unfocused++;
      }
      if (pos <= previous) stalls++;
      if (s['buffering'] == true) buffering++;
      require(s['playing'] == true, 'stopped');
      report(
        'elapsed=${watch.elapsed.inSeconds} positionMs=$pos stalls=$stalls buffering=$buffering rss=${ProcessInfo.currentRss} '
        'dt=${now - lastMs} advance=${pos - previous} ipc=${now - poll} '
        'engineMs=${s["engineMs"]} updates=${s["updates"]} '
        'bufferStarts=${(s["bufferStarts"] as int) - bufferStart} unfocused=$unfocused',
      );
      lastMs = now;
      previous = pos;
    }
    stage = 'restore';
    if (!foreground) {
      await player.show();
      await fullscreen(player, true);
    }
    await fullscreen(player, false);
    await owner.show();
    require((await status(player))['positionMs'] > previous, 'restore');
    require(unfocused == 0, 'lost-focus');
    require(stalls == 0 && previous - first >= seconds * 950, 'progress');
    report('restored deltaMs=${previous - first}');
  } catch (e) {
    report('stage=$stage error=${e.runtimeType}');
    rethrow;
  } finally {
    api.close();
    final childWindow = player;
    if (childWindow != null) {
      final removed = await requestChildWindowClose(
        request: () => childWindow.invokeMethod('close'),
        exists: () async => (await WindowController.getAll()).any(
          (w) => w.windowId == childWindow.windowId,
        ),
      );
      report('removed=$removed');
      require(removed, 'close');
    }
    await owner.setWindowMethodHandler(null);
    await root.delete(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS ||
      !const bool.fromEnvironment('REELNEST_SOAK') ||
      !const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE') ||
      seconds < 30) {
    exit(2);
  }
  if (args.isNotEmpty && args.first == 'multi_window') {
    await child();
    return;
  }
  try {
    await soak();
    report('passed');
    await stdout.flush();
    exit(0);
  } catch (_) {
    await stdout.flush();
    exit(1);
  }
}
