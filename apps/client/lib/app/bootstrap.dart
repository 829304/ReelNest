import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../features/playback/application/playback_providers.dart';
import '../features/music/application/music_providers.dart';
import '../features/playback/application/quick_preview_provider.dart';
import '../features/playback/application/external_playback_providers.dart';
import '../features/playback/application/external_playback_service.dart';
import '../features/metadata/application/tmdb_providers.dart';
import '../features/metadata/application/tmdb_batch_providers.dart';
import '../features/health/application/maintenance_task_providers.dart';
import '../features/metadata/application/metadata_supplement_providers.dart';
import '../features/metadata/application/automatic_tmdb_providers.dart';
import '../features/trakt/application/trakt_providers.dart';
import '../features/updates/application/update_provider.dart';
import '../features/playback/domain/transient_playback_target.dart';
import '../domain/media_source.dart';
import '../features/playback/application/marker_analysis_providers.dart';
import '../features/playback/presentation/player_window_app.dart';
import '../features/sources/application/source_providers.dart';
import '../features/sources/application/url_video_providers.dart';
import '../features/sources/application/emby_library_providers.dart';
import '../features/sources/application/remote_source_rules.dart';
import '../platform/app_platform.dart';
import '../platform/ios_orientation.dart';
import 'reelnest_app.dart';
import 'router.dart';
import '../features/settings/application/library_backup_actions.dart';
import '../features/vault/application/vault_controller.dart';
import '../storage/library_backup_store.dart';
import '../features/sources/application/automatic_scan_providers.dart';
import '../features/sources/application/emby_providers.dart';
import '../features/home/application/home_providers.dart';
import '../player/playback_diagnostics.dart';
import 'window_close_request.dart';
import '../storage/runtime_storage_paths.dart';
import 'portable_storage_failure_app.dart';

Future<void> bootstrap(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  // iOS (and other non-desktop targets) skip window_manager,
  // desktop_multi_window and portable-storage setup entirely.
  if (!isDesktopRuntime) {
    await lockIosPortrait();
    runApp(
      ProviderScope(
        overrides: [
          remoteLibraryFilterProvider.overrideWithValue(isIosVideoLibrary),
        ],
        child: const ReelNestApp(),
      ),
    );
    return;
  }
  await windowManager.ensureInitialized();
  try {
    await RuntimeStoragePaths.current.prepare();
  } catch (_) {
    runApp(const PortableStorageFailureApp());
    return;
  }
  final window = await WindowController.fromCurrentEngine();
  final args = window.arguments.isEmpty
      ? <String, dynamic>{}
      : jsonDecode(window.arguments) as Map<String, dynamic>;
  if (args['type'] == 'player') {
    PlayerWindowHost(
      window,
      (child) => ProviderScope(
        overrides: [
          externalPlaybackServiceProvider.overrideWithValue(
            ExternalWindowPlaybackLauncher(args['mainWindowId'] as String),
          ),
        ],
        child: child,
      ),
    ).start(args);
    return;
  }
  final runtime = _MainWindowRuntime(
    LibraryBackupStore(RuntimeStoragePaths.current),
    Platform.isWindows ? _startupVideoPath(arguments) : null,
  );
  await windowManager.setPreventClose(true);
  windowManager.addListener(runtime);
  await window.setWindowMethodHandler((call) async {
    final container = runtime.scope.value;
    if (call.method == 'authorizeVaultPlayback') {
      if (container == null || runtime.restoring.value) return false;
      final request = call.arguments as Map;
      try {
        return await container.read(vaultPlaybackAccessProvider)((
          sourceId: request['sourceId'] as String,
          localId: request['localId'] as String,
        ));
      } catch (_) {
        return false;
      }
    }
    if (call.method == 'openExternal') {
      try {
        if (container == null || runtime.restoring.value) {
          throw const SourceFailure('正在恢复数据库，请稍后再打开播放器。');
        }
        final payload = Map<String, dynamic>.from(call.arguments as Map);
        final launcher = container.read(externalPlaybackServiceProvider);
        if (payload['transient'] is Map) {
          await launcher.openTransient(
            TransientPlaybackTarget.fromJson(
              Map<String, dynamic>.from(payload['transient'] as Map),
            ),
          );
        } else {
          await launcher.openLibrary((
            sourceId: payload['sourceId'] as String,
            localId: payload['localId'] as String,
          ));
        }
        return null;
      } catch (error) {
        throw PlatformException(
          code: 'external_failed',
          message: error is SourceFailure ? error.message : '外部播放器不可用，请检查设置。',
        );
      }
    }
    if (call.method == 'remotePolicyChanged') {
      if (container != null && !runtime.restoring.value) {
        container.invalidate(remotePolicyProvider(call.arguments as String));
      }
      return null;
    }
    if (call.method == 'playbackCheckpoint' ||
        call.method == 'playbackChanged') {
      if (container != null && !runtime.restoring.value) {
        handlePlaybackChange(container, call);
      }
      return null;
    }
    throw UnsupportedError('Unknown main window method');
  });
  runApp(_MainWindowView(runtime: runtime));
}

String? _startupVideoPath(List<String> arguments) {
  final first = arguments.firstOrNull;
  if (first == '--') return arguments.skip(1).firstOrNull;
  return first == null || first.startsWith('-') ? null : first;
}

class _MainWindowView extends StatelessWidget {
  const _MainWindowView({required this.runtime});
  final _MainWindowRuntime runtime;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: runtime.scope,
    builder: (context, container, _) => ValueListenableBuilder(
      valueListenable: runtime.restoring,
      child: container == null
          ? null
          : UncontrolledProviderScope(
              key: ObjectKey(container),
              container: container,
              child: ReelNestApp(
                enableOnboarding: true,
                startupVideoPath: runtime.takeStartupVideoPath(),
              ),
            ),
      builder: (context, restoring, app) => Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (app != null) ExcludeFocus(excluding: restoring, child: app),
            if (restoring) ...[
              const ModalBarrier(color: Color(0xEE161920), dismissible: false),
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 16),
                    Text(
                      '正在恢复数据库…',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

void handlePlaybackChange(ProviderContainer container, MethodCall call) {
  final payload = call.arguments as Map;
  if (call.method == 'playbackCheckpoint') {
    container.read(playbackCheckpointProvider.notifier).refresh((
      sourceId: payload['sourceId'] as String,
      localId: payload['localId'] as String,
    ));
  } else if (call.method == 'playbackChanged') {
    refreshPlaybackViews(
      container,
      List<String>.from(payload['sourceIds'] as List),
    );
  }
}

/// Player windows commit to the shared database through their own engine.
/// Reload the affected source snapshots as well as individual resume records.
void refreshPlaybackViews(
  ProviderContainer container,
  Iterable<String> sourceIds,
) {
  container.invalidate(playbackCheckpointProvider);
  container.invalidate(playbackRecordProvider);
  container.invalidate(markerAnalysisEligibilityProvider);
  container.read(homePlaybackRevisionsProvider.notifier).refresh(sourceIds);
  container.read(embyOfflineProvider).request();
  for (final id in sourceIds.toSet()) {
    container.invalidate(embyVideoContentProvider(id));
    container.invalidate(remotePolicyProvider(id));
  }
}

class _MainWindowRuntime with WindowListener {
  _MainWindowRuntime(this.backups, this._startupVideoPath);

  final LibraryBackupStore backups;
  String? _startupVideoPath;

  String? takeStartupVideoPath() {
    final path = _startupVideoPath;
    _startupVideoPath = null;
    return path;
  }

  late final scope = ValueNotifier<ProviderContainer?>(_newContainer());
  final restoring = ValueNotifier(false);
  final diagnostics = PlaybackDiagnostics();
  Future<File>? _backup;
  bool _closing = false;

  ProviderContainer _newContainer({LibraryRestoreFeedback? feedback}) {
    final container = ProviderContainer(
      overrides: [
        musicBeforePlayProvider.overrideWithValue(() async {
          if (_closing || restoring.value) return false;
          return _closePlayers(diagnostics.begin());
        }),
        libraryBackupActionsProvider.overrideWithValue(
          LibraryBackupActions(
            store: backups,
            create: _createBackup,
            restore: _restore,
            feedback: feedback,
          ),
        ),
        if (feedback != null)
          routerProvider.overrideWith((ref) {
            final router = createRouter(initialLocation: '/settings');
            ref.onDispose(router.dispose);
            return router;
          }),
      ],
    );
    container.listen(vaultProvider, (previous, current) {
      if (previous?.asData?.value.unlocked == true &&
          current.asData?.value.unlocked != true) {
        unawaited(notifyPlayerVaultLock());
      }
    });
    // Read bounded task history without blocking first paint.
    container.read(markerAnalysisProvider);
    return container;
  }

  Future<File> _createBackup() {
    if (_closing || restoring.value) {
      throw const LibraryBackupFailure('数据库正在关闭或恢复，请稍后重试。');
    }
    return _backup ??= _backupCurrent().whenComplete(() {
      _backup = null;
    });
  }

  Future<File> _backupCurrent() async {
    // Open the current schema before using the standalone backup connection.
    await scope.value!
        .read(sourceRepositoryProvider)
        .database
        .customSelect('SELECT 1')
        .get();
    return backups.create();
  }

  Future<void> _restore(File selection) async {
    if (_closing || restoring.value || _backup != null) {
      throw const LibraryBackupFailure('数据库正在执行其他操作，请稍后重试。');
    }
    final container = scope.value!;
    final launcher = container.read(desktopPlaybackLauncherProvider);
    final trace = diagnostics.begin();
    restoring.value = true;
    LibraryRestoreFeedback? feedback;
    var detached = false;
    try {
      // Retire launches already in flight before enumerating player windows.
      await launcher.suspend();
      if (!await _closePlayers(trace)) {
        throw const LibraryBackupFailure('播放器仍在运行，请关闭播放窗口后重试。');
      }
      scope.value = null;
      detached = true;
      await WidgetsBinding.instance.endOfFrame;
      try {
        await _drain(container, trace);
        // Unlike normal shutdown, a close failure must abort a restore.
        if (container.exists(sourceRepositoryProvider)) {
          await container.read(sourceRepositoryProvider).close();
        }
      } finally {
        container.dispose();
      }
      final safety = await backups.restore(selection);
      feedback = (
        message: '数据库恢复完成，已保留安全备份 ${safety.uri.pathSegments.last}。',
        error: false,
      );
    } catch (error, stack) {
      trace.failure('database_restore_failed', error, stack);
      if (!detached) rethrow;
      feedback = (
        message: error is LibraryBackupFailure
            ? error.message
            : '数据库恢复失败，请检查备份文件、目录权限和可用空间。',
        error: true,
      );
    } finally {
      if (detached) {
        scope.value = _newContainer(feedback: feedback);
      } else {
        launcher.resume();
      }
      restoring.value = false;
    }
  }

  @override
  void onWindowClose() => unawaited(_close());

  Future<void> _close() async {
    if (_closing || restoring.value) return;
    _closing = true;
    final container = scope.value!;
    final trace = diagnostics.begin();
    trace.stage('main_window_close');
    try {
      final backup = _backup;
      if (backup != null) {
        await _step(trace, 'close_wait_for_backup', () async {
          await backup;
        });
      }
      if (!await _closePlayers(trace)) {
        trace.event('main_close_deferred');
        return; // User kept the player open after a checkpoint failure.
      }
      await _drain(container, trace);
      await _step(trace, 'close_database', () async {
        if (container.exists(sourceRepositoryProvider)) {
          await container.read(sourceRepositoryProvider).close();
        }
      });
      await _step(trace, 'close_providers', () async => container.dispose());
      // Request a native close after the channel reply has returned. Posting
      // WM_QUIT via destroy skips the normal HWND shutdown sequence on Windows.
      await windowManager.setPreventClose(false);
      windowManager.removeListener(this);
      trace.event('native_main_close_requested');
      await diagnostics.flush().timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
      await windowManager.close();
    } catch (error, stack) {
      trace.failure('main_window_close_failed', error, stack);
    } finally {
      _closing = false;
    }
  }

  Future<bool> _closePlayers(PlaybackTrace trace) async {
    for (final window in await WindowController.getAll()) {
      if (window.arguments.isEmpty) continue;
      final args = jsonDecode(window.arguments) as Map<String, dynamic>;
      if (args['type'] != 'player') continue;
      final closed = await requestChildWindowClose(
        request: () => window.invokeMethod<Object?>('close'),
        exists: () async => (await WindowController.getAll()).any(
          (w) => w.windowId == window.windowId,
        ),
        onError: (error, stack) =>
            trace.failure('child_close_reply_failed', error, stack),
      );
      if (!closed) return false;
    }
    return true;
  }

  Future<void> _drain(ProviderContainer container, PlaybackTrace trace) async {
    if (container.exists(musicPlaybackProvider)) {
      await _step(
        trace,
        'close_music_player',
        () => container.read(musicPlaybackProvider.notifier).close(),
      );
    }
    if (container.exists(musicRepositoryProvider)) {
      await _step(
        trace,
        'close_music_library',
        () => container.read(musicRepositoryProvider).close(),
      );
    }
    if (container.exists(quickPreviewSessionsProvider)) {
      await _step(trace, 'close_quick_previews', () async {
        final sessions = container.read(quickPreviewSessionsProvider).toList();
        await Future.wait<void>(sessions.map((session) => session.close()));
      });
    }
    if (container.exists(appUpdateProvider)) {
      container.read(appUpdateProvider.notifier).stop();
    }
    if (container.exists(traktProvider)) {
      await _step(
        trace,
        'close_trakt_sync',
        () => container.read(traktProvider.notifier).close(),
      );
    }
    // Stop automatic matching before draining metadata jobs/database writes.
    if (container.exists(automaticTmdbMatcherProvider)) {
      await _step(
        trace,
        'close_automatic_tmdb',
        () => container.read(automaticTmdbMatcherProvider).dispose(),
      );
    }
    // Stop file-event producers before database shutdown; dispose does not
    // wait for slow filesystem discovery and late watcher starts self-cancel.
    if (container.exists(automaticSourceScannerProvider)) {
      await _step(
        trace,
        'close_file_monitors',
        () => container.read(automaticSourceScannerProvider).dispose(),
      );
    }
    // Cancel every active producer before waiting for any one to drain. Do
    // not construct unused services just because the application is exiting.
    await _step(trace, 'close_external_playback', () async {
      if (container.exists(externalPlaybackServiceProvider)) {
        final service = container.read(externalPlaybackServiceProvider);
        if (service is ExternalPlaybackService) await service.dispose();
      }
    });
    await _step(
      trace,
      'close_background_tasks',
      () => Future.wait<void>([
        if (container.exists(urlVideoCoverServiceProvider))
          _closeTask(
            trace,
            'url_covers',
            () => container.read(urlVideoCoverServiceProvider).dispose(),
          ),
        if (container.exists(urlVideoHealthProvider))
          _closeTask(
            trace,
            'url_health',
            () => container.read(urlVideoHealthProvider.notifier).dispose(),
          ),
        if (container.exists(libraryMaintenanceProvider))
          _closeTask(
            trace,
            'library_maintenance',
            () => container.read(libraryMaintenanceProvider).dispose(),
          ),
        if (container.exists(metadataSupplementServiceProvider))
          _closeTask(
            trace,
            'metadata_supplement',
            () => container.read(metadataSupplementServiceProvider).dispose(),
          ),
        if (container.exists(tmdbBatchServiceProvider))
          _closeTask(
            trace,
            'tmdb_batch',
            () => container.read(tmdbBatchServiceProvider).dispose(),
          ),
        if (container.exists(tmdbMovieServiceProvider))
          _closeTask(
            trace,
            'metadata',
            () => container.read(tmdbMovieServiceProvider).dispose(),
          ),
        if (container.exists(tmdbSeriesServiceProvider))
          _closeTask(
            trace,
            'series_metadata',
            () => container.read(tmdbSeriesServiceProvider).dispose(),
          ),
        if (container.exists(markerAnalysisProvider))
          _closeTask(
            trace,
            'marker_analysis',
            () => container.read(markerAnalysisProvider).dispose(),
          ),
        if (container.exists(embyOfflineProvider))
          _closeTask(
            trace,
            'offline',
            () => container.read(embyOfflineProvider).dispose(),
          ),
        if (container.exists(embyCacheProvider))
          _closeTask(
            trace,
            'cache',
            () => container
                .read(embyCacheProvider)
                .dispose(
                  onProgress: (phase, milliseconds) => trace.event(
                    'close_cache_$phase',
                    durationMs: milliseconds,
                  ),
                ),
          ),
      ]),
    );
  }

  Future<void> _step(
    PlaybackTrace trace,
    String stage,
    Future<void> Function() work,
  ) async {
    trace.stage(stage);
    try {
      await work();
    } catch (error, stack) {
      // Drain the remaining owners even if one cleanup fails; a failed cache
      // cleanup must not leave the native close interception permanently on.
      trace.failure('${stage}_failed', error, stack);
    }
  }

  Future<void> _closeTask(
    PlaybackTrace trace,
    String name,
    Future<void> Function() close,
  ) async {
    trace.event('close_${name}_begin');
    try {
      await close();
      trace.event('close_${name}_completed');
    } catch (error, stack) {
      trace.failure('close_${name}_failed', error, stack);
      rethrow;
    }
  }
}
