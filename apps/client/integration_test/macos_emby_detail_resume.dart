// Isolated Release only. No credentials in window arguments or server progress writes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_playback.dart';
import 'package:reelnest/app/window_close_request.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/presentation/player_window_app.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_browse_repository.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:window_manager/window_manager.dart';

import 'local_playback_test.dart' as local;
import 'macos_emby_soak.dart' show require, report, status;

class _Memory implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async {
    value = v;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

class _ReadOnly extends EmbyClient {
  _ReadOnly() : super(deviceId: 'ReelNest-U95', deviceName: 'ReelNest');
  @override
  Future<void> reportPlayback(
    EmbySession session, {
    required String itemId,
    required String playSessionId,
    required EmbyPlaybackPhase phase,
    required Duration position,
    required Duration duration,
    required bool paused,
    bool transcoding = false,
    String? mediaSourceId,
    ScanCancellation? cancellation,
  }) async {}
}

class _Launch implements PlaybackLauncher {
  _Launch(this.owner, this.path);
  final WindowController owner;
  final String path;
  Completer<WindowController> opened = Completer();
  @override
  Future<void> open(MediaIdentity identity) async {
    opened.complete(
      DesktopPlaybackLauncher.openWindow({
        'type': 'player',
        'sourceId': identity.sourceId,
        'localId': identity.localId,
        'mainWindowId': owner.windowId,
        'testDatabase': path,
      }),
    );
  }
}

Future<void> pressPlay({required bool resumePlayback}) async {
  for (var i = 0; i < 100; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    VoidCallback? resume;
    void visit(Element e) {
      final w = e.widget;
      if (w is SourceSheetButton &&
          w.label == (resumePlayback ? '继续播放' : '播放')) {
        resume = w.onPressed;
      }
      e.visitChildren(visit);
    }

    visit(WidgetsBinding.instance.rootElement!);
    if (resume != null) {
      report('clickUs=${DateTime.now().microsecondsSinceEpoch}');
      resume!();
      return;
    }
  }
  throw StateError('resume');
}

Future<void> run(bool child) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  final window = await WindowController.fromCurrentEngine();
  final args = child
      ? jsonDecode(window.arguments) as Map<String, dynamic>
      : <String, dynamic>{};
  final root = child
      ? File(args['testDatabase'] as String).parent
      : await Directory.systemTemp.createTemp('u95-');
  final path = '${root.path}/test.sqlite';
  final repo = local.repository(path);
  final credential = _Memory();
  final connections = EmbyConnectionRepository(
    sources: repo,
    client: Future.value(_ReadOnly()),
    stores: (_) => credential,
  );
  final cache = EmbyCacheRepository(
    sources: repo,
    connections: connections,
    cacheDirectory: () async => root,
  );
  final launcher = _Launch(window, path);
  Widget scope(Widget page) => ProviderScope(
    // The fixture writes checkpoints directly to SQLite. Each remount must
    // read the new record instead of reusing the previous button's provider.
    key: UniqueKey(),
    overrides: [
      sourceRepositoryProvider.overrideWithValue(repo),
      embyConnectionProvider.overrideWithValue(connections),
      embyCacheProvider.overrideWithValue(cache),
      if (!child) playbackLauncherProvider.overrideWithValue(launcher),
    ],
    child: page,
  );
  if (child) {
    final owner = WindowController.fromWindowId(args['mainWindowId'] as String);
    credential.value = await owner.invokeMethod<String>('session');
    PlayerWindowHost(window, scope).start(args);
    return;
  }
  var stage = 'login';
  try {
    runApp(const SizedBox.shrink());
    await PlayerPreferencesRepository(repo.database)
        .rememberNumber('videoVolume', 0);
    report('ready');
    final address = stdin.readLineSync()!;
    require(Uri.parse(address).scheme == 'https', 'https');
    final source = await connections.connect(
      address,
      stdin.readLineSync()!,
      stdin.readLineSync()!,
    );
    stage = 'browse';
    final browse = EmbyBrowseRepository(repo, connections);
    final library = (await browse.catalog(
      source.id,
      ScanCancellation(),
    )).firstWhere((l) => l.collectionType == 'movies');
    final cursor = await browse.open(
      source.id,
      libraryId: library.id,
      cancellation: ScanCancellation(),
    );
    final movie = (await cursor.next()).firstWhere(
      (m) => !m.isSeries && (m.remote?.durationMs ?? 0) > 600000,
    );
    final id = movie.identity;
    stage = 'detail';
    final detail = await EmbyDetailRepository(
      sources: repo,
      connections: connections,
    ).load(id);
    require(detail.refreshError == null, 'detail');
    final records = PlaybackRepository(repo.database);
    final duration = Duration(milliseconds: movie.remote!.durationMs!);
    await records.save(id, position: duration ~/ 10, duration: duration);
    // The isolated child has no credential store. Keep the fixture-only
    // session export outside the timed path. Playback still checks policy.
    final exported = (await connections.session(source.id)).toJson();
    var allow = false;
    await window.setWindowMethodHandler((call) async {
      if (call.method == 'session' && allow) {
        allow = false;
        return jsonEncode({'session': exported, 'password': ''});
      }
      return null;
    });
    const compare = bool.fromEnvironment('REELNEST_STARTUP_COMPARE');
    var failures = 0;
    for (var round = 1; round <= (compare ? 4 : 2); round++) {
      final resumePlayback = !compare || round == 2 || round == 3;
      if (compare) {
        await records.save(
          id,
          position: resumePlayback ? duration ~/ 10 : Duration.zero,
          duration: duration,
        );
        report('begin=$round resume=$resumePlayback');
      }
      stage = 'button$round';
      final record = await records.read(id);
      final saved = record.position.inMilliseconds;
      final expected = record.resumePosition.inMilliseconds;
      require(
        resumePlayback
            ? saved > 10000 && expected == saved - 5000
            : saved == 0 && expected == 0,
        'rewind-rule',
      );
      launcher.opened = Completer();
      runApp(
        scope(
          MaterialApp(
            theme: AppTheme.dark,
            home: LocalMediaDetailPage(key: ValueKey(round), identity: id),
          ),
        ),
      );
      await window.show();
      allow = true;
      await pressPlay(resumePlayback: resumePlayback);
      stage = 'open$round';
      final player = await launcher.opened.future.timeout(
        const Duration(seconds: 15),
      );
      try {
        report('windowUs=${DateTime.now().microsecondsSinceEpoch}');
        final Map<dynamic, dynamic> start;
        try {
          start = await local.ready(
            player,
            minimumPosition: resumePlayback ? expected - 1000 : 0,
          );
        } catch (error) {
          // A failed cold open must not suppress the independent resume
          // measurement. Close the child in finally and fail the overall run.
          if (!compare) rethrow;
          failures++;
          report('openFailed=$round error=${error.runtimeType}');
          continue;
        }
        final pos = start['positionMs'] as int;
        report('round=$round savedMs=$saved resumedMs=$pos');
        require((pos - expected).abs() <= 1000, 'resume');
        await status(player);
        await local.ready(player, minimumPosition: saved + 6000);
      } finally {
        require(
          await requestChildWindowClose(
            request: () => player.invokeMethod('close'),
            exists: () async => (await WindowController.getAll()).any(
              (w) => w.windowId == player.windowId,
            ),
          ),
          'close',
        );
      }
      stage = 'save$round';
      final checkpoint = (await records.read(id)).position.inMilliseconds;
      report('checkpointMs=$checkpoint');
      require(checkpoint > saved + 3000, 'checkpoint');
    }
    require(failures == 0, 'startup-comparison');
  } catch (e) {
    report('stage=$stage error=${e.runtimeType}');
    rethrow;
  } finally {
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );
    await window.setWindowMethodHandler(null);
    await cache.dispose();
    connections.dispose();
    await repo.close();
    await root.delete(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS ||
      !const bool.fromEnvironment('REELNEST_SOAK') ||
      !Platform.resolvedExecutable.endsWith('/WindowReplay')) {
    exit(2);
  }
  final child = args.isNotEmpty && args.first == 'multi_window';
  try {
    await run(child);
    if (child) return;
    report('passed');
    await stdout.flush();
    exit(0);
  } catch (_) {
    exit(1);
  }
}
