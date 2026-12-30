import 'dart:convert';
import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../music/application/music_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../data/playback_repository.dart';
import '../../../domain/playback_record.dart';
import '../domain/transient_playback_target.dart';
import '../domain/external_player_settings.dart';
import '../data/external_player_settings_repository.dart';
import 'external_playback_service.dart';
import 'external_playback_providers.dart';
import 'transient_playback_resolver.dart';

final playbackRepositoryProvider = Provider<PlaybackRepository>(
  (ref) => PlaybackRepository(ref.watch(sourceRepositoryProvider).database),
);
final playbackRecordProvider = FutureProvider.autoDispose
    .family<PlaybackRecord, MediaIdentity>((ref, id) {
      ref.watch(sourceChangesProvider);
      return ref.watch(playbackRepositoryProvider).read(id);
    });

// Only cards for the currently playing item need a separate SQLite read.
final playbackCheckpointProvider =
    NotifierProvider<PlaybackCheckpoint, MediaIdentity?>(
      PlaybackCheckpoint.new,
    );

class PlaybackCheckpoint extends Notifier<MediaIdentity?>
    with WidgetsBindingObserver {
  MediaIdentity? _pending;

  @override
  MediaIdentity? build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      _pending = null;
      WidgetsBinding.instance.removeObserver(this);
    });
    return null;
  }

  void refresh(MediaIdentity id) {
    // The player commits independently. Coalesce hidden-window reads, but
    // keep visible, unfocused detail pages live while the player has focus.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden) {
      _pending = id;
      return;
    }
    _pending = null;
    ref.invalidate(playbackRecordProvider(id));
    state = id;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final id = _pending;
    if (id != null &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.resumed)) {
      refresh(id);
    }
  }
}

abstract interface class PlaybackLauncher {
  Future<void> open(MediaIdentity identity);
}

abstract interface class PlaybackTargetLauncher implements PlaybackLauncher {
  Future<void> openTransient(TransientPlaybackTarget target);
}

final desktopPlaybackLauncherProvider = Provider<DesktopPlaybackLauncher>(
  (ref) => DesktopPlaybackLauncher(
    beforeOpen: () async {
      if (ref.exists(embyImagePipelineProvider)) {
        ref.read(embyImagePipelineProvider).trimIdleArtwork();
      }
      if (ref.exists(musicPlaybackProvider) &&
          ref.read(musicPlaybackProvider).current != null) {
        await ref.read(musicPlaybackProvider.notifier).stop();
      }
    },
  ),
);
final playbackLauncherProvider = Provider<PlaybackLauncher>(
  (ref) => PreferredPlaybackLauncher(
    builtIn: ref.watch(desktopPlaybackLauncherProvider),
    settings: ref.watch(externalPlayerSettingsRepositoryProvider),
    external: ref.watch(externalPlaybackServiceProvider),
    authorizeVault: ref.watch(vaultPlaybackAccessProvider),
    requiresBuiltIn: (identity) async {
      final sources = ref.read(sourceRepositoryProvider);
      final source = await sources.source(
        identity.sourceId,
        includeCounts: false,
      );
      // Series-level Play still selects a resume episode in the built-in
      // player. An individual FTP episode can use the preferred player.
      return source.kind == MediaSourceKind.ftp &&
          (await sources.media(identity)).isSeries;
    },
    classifyFile: (path) =>
        vaultFileIdentity(ref.read(sourceRepositoryProvider), path),
  ),
);

class PreferredPlaybackLauncher
    implements PlaybackTargetLauncher, VersionPlaybackLauncher {
  PreferredPlaybackLauncher({
    required this.builtIn,
    required this.settings,
    required this.external,
    this.authorizeVault,
    this.requiresBuiltIn,
    this.classifyFile,
  });
  final PlaybackTargetLauncher builtIn;
  final ExternalPlayerSettingsRepository settings;
  final ExternalPlaybackLauncher external;
  final Future<bool> Function(MediaIdentity)? authorizeVault;
  final Future<bool> Function(MediaIdentity)? requiresBuiltIn;
  final Future<MediaIdentity?> Function(String)? classifyFile;
  @override
  Future<void> open(MediaIdentity identity) => _launch(identity, null);
  @override
  Future<void> openVersion(MediaIdentity identity, String version) =>
      _launch(identity, version);
  Future<void> _launch(MediaIdentity identity, String? version) async {
    final private = await authorizeVault?.call(identity) ?? false;
    if (!private &&
        (await settings.load()).mode == ExternalPlayerMode.external &&
        !(await requiresBuiltIn?.call(identity) ?? false)) {
      if (version != null) return launchVersion(external, identity, version);
      await external.openLibrary(identity);
    } else {
      if (version != null) return launchVersion(builtIn, identity, version);
      await builtIn.open(identity);
    }
  }

  @override
  Future<void> openTransient(TransientPlaybackTarget target) async {
    final private = target.local
        ? await classifyFile?.call(target.location)
        : null;
    if (private != null) await authorizeVault?.call(private);
    if (private == null &&
        (await settings.load()).mode == ExternalPlayerMode.external) {
      await external.openTransient(target);
    } else {
      await builtIn.openTransient(target);
    }
  }
}

/// A batch in the main engine can change markers while a player is already
/// open. Send only source identities; its session re-reads its own current item.
Future<void> notifyPlayerMarkerChanges(Set<String> sourceIds) async {
  for (final window in await WindowController.getAll()) {
    try {
      if (window.arguments.isEmpty ||
          (jsonDecode(window.arguments) as Map)['type'] != 'player') {
        continue;
      }
      await window
          .invokeMethod('playbackMarkersChanged', {
            'sourceIds': sourceIds.toList(),
          })
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Closing an old player never turns a committed analysis into failure.
    }
  }
}

Future<void> notifyPlayerVaultLock() async {
  try {
    for (final window in await WindowController.getAll()) {
      try {
        if (window.arguments.isEmpty ||
            (jsonDecode(window.arguments) as Map)['type'] != 'player') {
          continue;
        }
        await window
            .invokeMethod('vaultLocked')
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // A concurrently closing window can unregister its window handler.
      }
    }
  } catch (_) {
    // Window enumeration may be unavailable while the app shuts down.
  }
}

/// Main and player windows have separate engines. Keep one video window and
/// send only media identity; paths and access checks are resolved afresh there.
class DesktopPlaybackLauncher
    implements PlaybackTargetLauncher, VersionPlaybackLauncher {
  DesktopPlaybackLauncher({this.beforeOpen});

  final Future<void> Function()? beforeOpen;
  Future<void> _operations = Future.value();
  bool _suspended = false;

  Future<void> suspend() {
    _suspended = true;
    return _operations;
  }

  void resume() => _suspended = false;

  @override
  Future<void> openVersion(MediaIdentity identity, String version) =>
      _enqueue(() => _open(identity, version: version));
  @override
  Future<void> open(MediaIdentity identity) => _enqueue(() => _open(identity));

  @override
  Future<void> openTransient(TransientPlaybackTarget target) =>
      _enqueue(() => _open(target.identity, transient: target));

  Future<void> _enqueue(Future<void> Function() open) {
    if (_suspended) {
      return Future.error(const SourceFailure('正在恢复数据库，请稍后再播放。'));
    }
    final next = _operations.then((_) => open());
    _operations = next.catchError((Object _) {});
    return next;
  }

  Future<void> _open(
    MediaIdentity identity, {
    String? version,
    TransientPlaybackTarget? transient,
  }) async {
    await beforeOpen?.call();
    final current = await WindowController.fromCurrentEngine();
    final payload = {
      'type': 'player',
      'sourceId': identity.sourceId,
      'localId': identity.localId,
      'mediaVersion': ?version,
      'mainWindowId': current.windowId,
      if (transient != null) 'transient': transient.toJson(),
    };
    await openWindow(payload);
  }

  static Future<WindowController> openWindow(
    Map<String, dynamic> payload,
  ) async {
    for (final window in await WindowController.getAll()) {
      if (window.arguments.isEmpty) continue;
      final args = jsonDecode(window.arguments) as Map<String, dynamic>;
      if (args['type'] != 'player' ||
          args['mainWindowId'] != payload['mainWindowId']) {
        continue;
      }
      if (!await _waitForChannel(window)) continue;
      try {
        final accepted = await window
            .invokeMethod('play', payload)
            .timeout(const Duration(seconds: 30));
        if (accepted == false) continue;
        // A parked host acknowledges the command before the new widget
        // registers its handler. Active players finish switching inline.
        if (accepted == true && !await _waitForChannel(window)) continue;
        return window;
      } on WindowChannelException {
        if (await _exists(window)) rethrow;
      }
    }
    final created = await WindowController.create(
      WindowConfiguration(arguments: jsonEncode(payload), hiddenAtLaunch: true),
    );
    if (!await _waitForChannel(created)) {
      throw const SourceFailure('播放器窗口已关闭，请重试。');
    }
    return created;
  }

  static Future<bool> _exists(WindowController window) async =>
      (await WindowController.getAll()).any(
        (w) => w.windowId == window.windowId,
      );

  static Future<bool> _waitForChannel(WindowController window) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final status = await window
            .invokeMethod<Map>('status')
            .timeout(const Duration(milliseconds: 500));
        if (status?['retiring'] == true) return false;
        if (status?['closing'] != true && status?['starting'] != true) {
          return true;
        }
      } on WindowChannelException {
        if (!await _exists(window)) return false;
      } on TimeoutException {
        // Retry the readiness probe without duplicating a playback command.
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('播放器窗口未能启动，请重试。');
  }
}
