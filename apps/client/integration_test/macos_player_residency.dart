// Standalone, isolated macOS Release only. Optional Emby mode reads a private stdin pipe.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming, FramePhase;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' show TestFailure;
import 'package:reelnest/app/window_close_request.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';

import 'macos_emby_soak.dart' as live;

import 'package:reelnest/features/playback/domain/transient_playback_target.dart';
import 'package:window_manager/window_manager.dart';

import '../test/support/video_fixture.dart';
import 'local_playback_test.dart' as local;
import 'macos_emby_artwork.dart' show footprint;
import 'macos_metal_probe.dart';

int get _seconds {
  final seconds = int.parse(
    Platform.environment['REELNEST_SOAK_SECONDS'] ?? '10',
  );
  if (seconds < 10 || seconds > 600 || seconds % 10 != 0) {
    throw ArgumentError('soak seconds');
  }
  return seconds;
}

// Measure Flutter UI work separately from the decoder's video frame rate.
void _sampleChildFrames() {
  final builds = <int>[];
  final rasters = <int>[];
  int? previous, previousBuild, previousRaster;
  var sequence = 0;
  int repeated = 0, backwards = 0;
  void record(List<FrameTiming> frames) {
    for (final frame in frames) {
      final stamp = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      final build = frame.timestampInMicroseconds(FramePhase.buildStart);
      final raster = frame.timestampInMicroseconds(FramePhase.rasterStart);
      final buildDelta = build - (previousBuild ?? build);
      final rasterDelta = raster - (previousRaster ?? raster);
      previousBuild = build;
      previousRaster = raster;
      final delta = stamp - (previous ?? stamp);
      if (previous == stamp) repeated++;
      if (previous != null && stamp < previous!) backwards++;
      previous = stamp;
      sequence++;
      if (sequence <= 10 ||
          delta < 0 ||
          buildDelta < 0 ||
          rasterDelta < 0 ||
          frame.buildDuration.inMicroseconds > 16667 ||
          frame.rasterDuration.inMicroseconds > 16667) {
        stdout.writeln(
          'U22 frame=$sequence start=$build engineFrame=${frame.frameNumber} '
          'buildDeltaUs=$buildDelta rasterDeltaUs=$rasterDelta '
          'vsyncDeltaUs=$delta buildUs=${frame.buildDuration.inMicroseconds} rasterUs=${frame.rasterDuration.inMicroseconds}',
        );
      }
      builds.add(frame.buildDuration.inMicroseconds);
      rasters.add(frame.rasterDuration.inMicroseconds);
    }
  }

  final binding = WidgetsBinding.instance;
  // Read on the existing sampling timer. Do not keep the UI drawing to
  // measure the display, and do not assume a fixed refresh rate.
  void displaySample(int tick) {
    final view = binding.platformDispatcher.implicitView;
    if (view == null) return;
    stdout.writeln(
      'U28 displayTick=$tick scaleMilli=${(view.devicePixelRatio * 1000).round()} '
      'refreshMilliHz=${(view.display.refreshRate * 1000).round()}',
    );
  }

  displaySample(0);
  binding.addTimingsCallback(record);
  final seconds = _seconds;
  Timer.periodic(const Duration(seconds: 10), (timer) {
    displaySample(timer.tick);
    if (timer.tick * 10 >= seconds) {
      timer.cancel();
      binding.removeTimingsCallback(record);
    }
    if (builds.isEmpty) {
      // Keep the strict UI check intact. A responsive isolate can have no
      // Flutter timings when only the native video texture is changing.
      stdout.writeln(
        'U25 noTimings tick=${timer.tick} enabled=${binding.framesEnabled} '
        'scheduled=${binding.hasScheduledFrame}',
      );
      return;
    }
    builds.sort();
    rasters.sort();
    final p95 = (builds.length * .95).ceil() - 1;
    stdout.writeln(
      'U19 frames=${builds.length} buildP95us=${builds[p95]} '
      'tick=${timer.tick} repeat=$repeated backwards=$backwards buildMax=${builds.last} rasterMax=${rasters.last} '
      'buildOver16ms=${builds.where((v) => v > 16667).length} rasterP95us=${rasters[p95]} rasterOver16ms=${rasters.where((v) => v > 16667).length}',
    );
    builds.clear();
    rasters.clear();
    repeated = backwards = 0;
  });
}

// Sample quiet time only after pause commands and decoder buffers settle.
Future<void> _checkPause(WindowController child) async {
  Future<Map> state(bool playing) async {
    final status = await live.status(child);
    if (status['playing'] != playing ||
        status['focused'] != false ||
        status['fullscreen'] != false) {
      throw StateError('probe state');
    }
    return status;
  }

  Future<void> setPlaying(bool playing) async {
    final accepted = await child
        .invokeMethod<bool>('probePlaying', playing)
        .timeout(const Duration(seconds: 5));
    if (accepted != true) throw StateError('toggle');
    await Future<void>.delayed(const Duration(seconds: 2));
  }

  Future<Map> sample(String phase) async {
    final status = await state(false);
    final counts = await const MethodChannel('reelnest/engine_probe')
        .invokeMapMethod<String, int>('processCounters')
        .timeout(const Duration(seconds: 5));
    if (counts == null || counts['cpuUs'] == null) throw StateError('counters');
    stdout.writeln(
      "U24 $phase position=${status['positionMs']} updates=${status['updates']} cpuUs=${counts['cpuUs']} uptimeNs=${counts['uptimeNs']} wakeups=${counts['wakeups']}",
    );
    return status;
  }

  await setPlaying(false);
  final start = await sample('paused');
  await Future<void>.delayed(const Duration(seconds: 15));
  final end = await sample('still');
  if (start['positionMs'] != end['positionMs']) throw StateError('pause drift');
  await setPlaying(true);
  final resumed = await state(true);
  if ((resumed['positionMs'] as int) <= (end['positionMs'] as int)) {
    throw StateError('resume');
  }
  stdout.writeln('U24 resumed=true');
}

// Exercise the native JSON handler without showing an IME or requesting focus.
Future<void> _checkTextInput() async {
  const channel = MethodChannel('flutter/textinput', JSONMethodCodec());
  for (var id = 1; id <= 2; id++) {
    await channel.invokeMethod<void>('TextInput.setClient', [
      id,
      const TextInputConfiguration().toJson(),
    ]);
    try {
      for (final value in const [
        TextEditingValue(
          text: 'Reel 电影',
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 5, end: 7),
        ),
        TextEditingValue(
          text: 'Reel 电影 🎬',
          selection: TextSelection.collapsed(offset: 10),
        ),
      ]) {
        await channel.invokeMethod<void>(
          'TextInput.setEditingState',
          value.toJSON(),
        );
      }
    } finally {
      await channel.invokeMethod<void>('TextInput.clearClient');
    }
  }
}

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS ||
      !const bool.fromEnvironment('REELNEST_ENGINE_PROBE') ||
      !const bool.fromEnvironment('REELNEST_MEMORY_LIFECYCLE') ||
      !const bool.fromEnvironment('REELNEST_SOAK')) {
    exit(2);
  }
  WidgetsFlutterBinding.ensureInitialized();
  if (args.firstOrNull == 'multi_window') {
    final child = await WindowController.fromCurrentEngine();
    if (child.arguments != 'empty' &&
        !jsonDecode(child.arguments).containsKey('sourceId')) {
      _sampleChildFrames();
      await live.child();
      return;
    }
    if (child.arguments != 'empty') {
      await local.startPlayer();
      return;
    }
    await windowManager.ensureInitialized();
    runApp(const ColoredBox(color: Color(0xff101010)));
    await child.setWindowMethodHandler((call) async {
      if (call.method == 'checkInput') {
        await _checkTextInput();
        return true;
      }
      if (call.method == 'close') {
        await const MethodChannel('reelnest/player_window')
            .invokeMethod<void>('closeCommitted');
      }
      return true;
    });
    await child.show();
    return;
  }
  if (!['empty', 'video', 'emby', 'loopback'].contains(args.firstOrNull)) {
    exit(2);
  }
  final loopback = args.first == 'loopback';
  final remote = args.first == 'emby' || loopback;
  stdout.writeln(
    "U18 spaceEfficient=${Platform.environment['MallocSpaceEfficient'] == '1'}",
  );
  final empty = args.first == 'empty';
  final rounds = args.length >= 2 ? int.parse(args[1]) : 6;
  final relief = args.length == 3 && args[2] == 'relief';
  final park = args.length == 3 && args[2] == 'park' && args.first == 'video';
  if (args.length > 2 && !relief && !park) exit(2);
  if (rounds < 1 || rounds > 30) exit(2);
  await windowManager.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xff161617)));
  final owner = await WindowController.fromCurrentEngine();
  final root = await Directory.systemTemp.createTemp('player-residency-');
  final metal = MetalProbe.open();
  final clock = Stopwatch()..start();
  Future<void> sample(String phase, int cycle, {bool idle = false}) async {
    final windows = (await WindowController.getAll()).length;
    final engines = await local.nativeEngineCount();
    final managers = await const MethodChannel('reelnest/engine_probe')
        .invokeMethod<int>('closedManagers');
    const probe = MethodChannel('reelnest/engine_probe');
    Future<Map<String, int>> counts() async {
      final values = await probe.invokeMapMethod<String, int>('children');
      if (values == null || values.length != 4) throw StateError('probe');
      return values;
    }

    var children = await counts();
    if (idle &&
        children['windows'] == 1 &&
        children['controllers'] == 0 &&
        children['channels'] == 0) {
      // A background AppKit window can also await a run-loop turn after
      // input context disposal without being the current event's window.
      stdout.writeln('U20 beforeEvent cycle=$cycle children=$children');
      await probe.invokeMethod<bool>('advanceEvent');
      for (var attempt = 0; attempt < 10; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        children = await counts();
        if (children['windows'] == 0) break;
      }
    }
    stdout.writeln('U19 $phase cycle=$cycle children=$children');
    stdout.writeln(
      'U16 $phase cycle=$cycle ms=${clock.elapsedMilliseconds} windows=$windows engines=$engines closedManagers=$managers rss=${ProcessInfo.currentRss} phys=${footprint()} metal=${metal?.bytes}',
    );
    if (remote) {
      final stats = await probe
          .invokeMapMethod<String, int>('processCounters')
          .timeout(const Duration(seconds: 5));
      if (stats == null || stats['cpuUs'] == null) {
        throw StateError('process counters');
      }
      stdout.writeln(
        'U21 $phase cycle=$cycle ${stats.entries.map((e) => "${e.key}=${e.value}").join(" ")}',
      );
    }
    await stdout.flush();
    if (idle &&
        (windows != 1 ||
            engines != 1 ||
            managers != 0 ||
            children.values.any((count) => count != 0))) {
      throw StateError('retirement');
    }
  }

  final api = args.first == 'emby'
      ? EmbyClient(deviceId: 'ReelNest-U117', deviceName: 'ReelNest')
      : null;
  var ok = false;
  try {
    final database = '${root.path}/test.sqlite';
    late Future<WindowController> Function() open;
    if (remote) {
      final repo = local.repository(database);
      try {
        await PlayerPreferencesRepository(repo.database)
            .rememberNumber('videoVolume', 0);
      } finally {
        await repo.close();
      }
    }
    if (loopback) {
      final port = int.parse(Platform.environment['REELNEST_FIXTURE_PORT']!);
      if (port < 1024 || port > 65535) exit(2);
      final uri = Uri.http('127.0.0.1:$port', '/bars.mp4');
      open = () => live.openStream(
        uri,
        owner,
        database,
        Stopwatch(),
        loopbackFixture: true,
      );
    } else if (api != null) {
      if (stdin.hasTerminal && stdin.echoMode) throw StateError('stdin');
      stdout.writeln('U17 ready');
      await stdout.flush();
      final url = stdin.readLineSync()!;
      if (Uri.parse(url).scheme != 'https') throw StateError('https');
      final session = await api.authenticate(
        url,
        stdin.readLineSync()!,
        stdin.readLineSync()!,
      );
      stdout.writeln('U17 authenticated');
      final media = await _highRateMovie(api, session);
      open = () async {
        final resource = await api.preparePlayback(session, media);
        return live.openStream(resource.uri, owner, database, Stopwatch());
      };
    } else {
      var payload = 'empty';
      if (park) {
        // Transient streams must never park. Use an indexed, non-private file.
        final media = Directory('${root.path}/media');
        const name = 'ReelNest.Sample.avi';
        await createVideoFixture('${media.path}/$name');
        final sources = local.repository(database);
        try {
          final source = await sources.add(
            kind: MediaSourceKind.localFolder,
            name: 'Local fixture',
            location: media.path,
            minimumFileSize: 0,
          );
          await sources.scan(source.id);
          payload = jsonEncode({
            'type': 'player',
            'sourceId': source.id,
            'localId': name,
            'mainWindowId': owner.windowId,
            'testDatabase': database,
          });
        } finally {
          await sources.close();
        }
      } else if (!empty) {
        final file = await createVideoFixture('${root.path}/bars.avi');
        final target = TransientPlaybackTarget.file(file.path);
        payload = jsonEncode({
          'type': 'player',
          'sourceId': target.identity.sourceId,
          'localId': target.identity.localId,
          'mainWindowId': owner.windowId,
          'testDatabase': database,
          'transient': target.toJson(),
        });
      }
      open = () =>
          WindowController.create(WindowConfiguration(arguments: payload));
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    await sample('base', 0, idle: true);
    await Future<void>.delayed(const Duration(seconds: 2));
    var failed = 0;
    var consecutiveFailures = 0;
    for (var i = 1; i <= rounds; i++) {
      final startup = Stopwatch()..start();
      final child = await open();
      var start = 0;
      try {
        if (empty) {
          var ready = false;
          for (var n = 0; n < 40 && !ready; n++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            try {
              ready = await child.invokeMethod('ready') == true;
            } on Exception {
              if (n == 39) rethrow;
            }
          }
          if (!ready) throw StateError('control not ready');
          if (await child.invokeMethod('checkInput') != true) {
            throw StateError('child text input');
          }
          stdout.writeln('U20 childInput cycle=$i');
          await Future<void>.delayed(const Duration(seconds: 1));
        } else {
          final first = await local.ready(child, minimumPosition: 1000);
          stdout.writeln('U19 cycle=$i readyMs=${startup.elapsedMilliseconds}');
          start = first['positionMs'] as int;
          if (remote && first['volume'] != 0) throw StateError('mute');
          if (first['playing'] != true) throw StateError('play');
        }
        await sample('open', i);
        final seconds = remote ? _seconds : 2;
        if (remote) {
          final watch = Stopwatch()..start();
          var previous = start;
          for (var t = 5; t <= seconds; t += 5) {
            await Future<void>.delayed(Duration(seconds: t) - watch.elapsed);
            final status = await live.status(child);
            final position = status['positionMs'] as int;
            final elapsed = watch.elapsedMilliseconds;
            stdout.writeln(
              "U21 media t=$t elapsed=$elapsed position=$position drift=${position - start - elapsed} engine=${status['engineMs']} updates=${status['updates']} buffers=${status['bufferStarts']} buffering=${status['buffering']}",
            );
            if (status['focused'] != false || status['fullscreen'] != false) {
              throw StateError('visibility');
            }
            if (position <= previous || status['playing'] != true) {
              throw StateError('stalled');
            }
            previous = position;
            await sample('play$t', i);
          }
        } else {
          await Future<void>.delayed(Duration(seconds: seconds));
        }
        if (!empty) {
          // Heap inspection can suspend the process. Check media time
          // rather than assuming two wall-clock seconds of playback.
          final last = await local.ready(
            child,
            minimumPosition: start + seconds * 1000,
          );
          if (remote && last['volume'] != 0) throw StateError('mute');
          if (last['playing'] != true) throw StateError('progress');
          stdout.writeln(
            "U16 progress cycle=$i from=$start to=${last['positionMs']}",
          );
        }
        if (loopback && Platform.environment['REELNEST_PAUSE_CHECK'] == '1') {
          await _checkPause(child);
        }
        consecutiveFailures = 0;
      } on TestFailure {
        // Keep failed opens in the retirement series without logging the URL.
        // A failed round always fails the run, even if later rounds play.
        if (!remote) rethrow;
        failed++;
        consecutiveFailures++;
        stdout.writeln('U17 notReady cycle=$i started=${start > 0}');
      } finally {
        if (remote) await owner.setWindowMethodHandler(null);
        if (park) {
          await child.invokeMethod('close', 'allowReuse');
          final status = await child.invokeMethod<Map>('status');
          if (status?['idle'] != true || status?['visible'] != false) {
            throw StateError('park');
          }
        } else {
          final closed = await requestChildWindowClose(
            request: () => child.invokeMethod('close'),
            exists: () async => (await WindowController.getAll()).any(
              (w) => w.windowId == child.windowId,
            ),
          );
          if (!closed) throw StateError('close');
        }
      }
      await sample(park ? 'parked' : 'closed', i);
      await Future<void>.delayed(const Duration(seconds: 8));
      await sample('idle', i, idle: true);
      if (empty) {
        await _checkTextInput();
        stdout.writeln('U20 mainInput cycle=$i');
      }
      if (relief) {
        final report = await const MethodChannel('reelnest/engine_probe')
            .invokeMapMethod<String, int>('allocatorRelief')
            .timeout(const Duration(seconds: 5));
        if (report == null) throw StateError('missing allocator sample');
        stdout.writeln(
          "U18 cycle=$i reported=${report['reported']} us=${report['us']}",
        );
        await sample('relieved', i, idle: true);
      }
      if (consecutiveFailures >= 2) throw StateError('consecutive failures');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    await Future<void>.delayed(const Duration(seconds: 10));
    await sample('final', rounds, idle: true);
    if (relief) {
      await Future<void>.delayed(const Duration(seconds: 40));
      await sample('minute', rounds, idle: true);
    }
    await Future<void>.delayed(const Duration(seconds: 5));
    ok = failed == 0;
  } on EmbyFailure catch (e) {
    stdout.writeln('U17 failure=${e.kind.name} status=${e.status}');
  } catch (e) {
    stdout.writeln('U16 failure=${e.runtimeType}');
  } finally {
    api?.close();
    metal?.dispose();
    await root.delete(recursive: true);
  }
  stdout.writeln('U16 passed=$ok');
  await stdout.flush();
  exit(ok ? 0 : 1);
}

// Select one fixed original stream by server-reported container bitrate.
// Do not infer bitrate from resolution or persist any item or account IDs.
Future<RemoteMediaMetadata> _highRateMovie(
  EmbyClient api,
  EmbySession session,
) async {
  for (final library in (await api.libraries(
    session,
  )).where((l) => l.collectionType == 'movies').take(3)) {
    final page = await api.itemPage(
      session,
      parentId: library.id,
      start: 0,
      limit: 60,
      // The videosOnly projection omits MediaSources and container bitrate.
      videosOnly: false,
    );
    for (final item in page.items) {
      if (item.type != 'movie' ||
          (item.integer('RunTimeTicks') ?? 0) < (_seconds + 50) * 10000000) {
        continue;
      }
      final source = item.mediaSource;
      final rate = source['Bitrate'];
      final id = source['Id'];
      if (rate is! num || rate < 20000000 || id is! String || id.isEmpty) {
        continue;
      }
      stdout.writeln('U17 sourceBps=${rate.toInt()}');
      return RemoteMediaMetadata(
        externalId: item.id,
        mediaSourceId: id,
        container: source['Container'] as String?,
      );
    }
  }
  stdout.writeln('U17 noEligibleSource');
  throw StateError('bitrate');
}
