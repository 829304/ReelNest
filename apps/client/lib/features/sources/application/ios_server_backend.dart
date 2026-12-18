import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/remote_media_models.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_options.dart';
import '../data/emby_connection_repository.dart';
import '../data/source_repository.dart';
import 'emby_providers.dart';
import 'remote_source_rules.dart';
import 'source_providers.dart';

/// UI-free iOS server backend.
///
/// The iOS UI layer (P3+) talks to this service for connect, select-libraries,
/// sync, re-authentication and removal. All validation, credential storage,
/// source mutations and sync scheduling stay in the shared desktop
/// repositories so both platforms keep identical behavior.
class IosServerBackend {
  IosServerBackend({
    required this.connections,
    required this.sources,
    required this.scan,
    required this.cancelScan,
    required this.invalidateReachability,
  });

  final EmbyConnectionRepository connections;
  final SourceRepository sources;
  final Future<void> Function(String sourceId) scan;
  final void Function(String sourceId) cancelScan;
  final void Function() invalidateReachability;

  /// Connects a remote server, stores credentials and source metadata, then
  /// optionally starts the initial sync. Mirrors the P2 add flow: sync runs
  /// through [SourceScans] so progress/cancel state is observable.
  Future<MediaSource> addServer({
    required MediaSourceKind kind,
    required String server,
    String username = '',
    String password = '',
    String token = '',
    bool includeInMetadataFetch = true,
    bool includeInHealthCheck = true,
    RemoteTraceSyncMode remoteTraceSyncMode = RemoteTraceSyncMode.bidirectional,
    bool startSync = true,
  }) async {
    validateRemoteConnectionInput(
      kind: kind,
      server: server,
      username: username,
      token: token,
    );
    final options = remoteSourceOptions(
      includeInMetadataFetch: includeInMetadataFetch,
      includeInHealthCheck: includeInHealthCheck,
      remoteTraceSyncMode: remoteTraceSyncMode,
    );
    final source = kind == MediaSourceKind.plex
        ? await connections.connectPlex(server, token, options: options)
        : await connections.connect(
            server,
            username,
            password,
            kind: kind,
            options: options,
          );
    invalidateReachability();
    if (startSync) unawaited(scan(source.id));
    return source;
  }

  /// Replaces the stored credentials without changing the source identity or
  /// index. Plex uses [token]; Emby/Jellyfin use [username] and [password].
  Future<void> reauthenticate(
    String sourceId, {
    String username = '',
    String password = '',
    String token = '',
  }) async {
    final source = await sources.source(sourceId, includeCounts: false);
    if (!source.kind.isRemoteVideoSource) {
      throw const SourceFailure('该来源不是受支持的媒体服务器。');
    }
    if (source.kind == MediaSourceKind.plex) {
      await connections.reauthenticatePlex(sourceId, token);
    } else {
      await connections.reauthenticate(sourceId, username, password);
    }
    invalidateReachability();
  }

  /// Library list available for selection on iOS (photos are hidden).
  Future<List<EmbyLibrary>> selectableLibraries(String sourceId) async =>
      selectableEmbyLibraries(await connections.libraries(sourceId));

  /// Saves the library scope and participation policy. Scope changes start a
  /// sync unless [syncOnScopeChange] is false; reachability is refreshed
  /// because the server may have been reachable only before re-auth/removal.
  Future<IosLibrarySelectionResult> saveLibrarySelection(
    String sourceId, {
    required bool all,
    Iterable<String> selected = const [],
    bool? includeInMetadataFetch,
    bool? includeInHealthCheck,
    RemoteTraceSyncMode? remoteTraceSyncMode,
    bool syncOnScopeChange = true,
  }) async {
    final before = await sources.source(sourceId, includeCounts: false);
    final updated = await connections.selectLibraries(
      sourceId,
      all: all,
      selected: selected,
      metadata: includeInMetadataFetch,
      health: includeInHealthCheck,
      trace: remoteTraceSyncMode,
    );
    final scopeChanged = remoteLibraryScopeChanged(
      before.options,
      updated.options,
    );
    invalidateReachability();
    if (scopeChanged && syncOnScopeChange) unawaited(scan(sourceId));
    return IosLibrarySelectionResult(
      source: updated,
      scopeChanged: scopeChanged,
    );
  }

  Future<void> sync(String sourceId) => scan(sourceId);

  void cancelSync(String sourceId) => cancelScan(sourceId);

  /// Removes the source and its generated index. Active syncs must be
  /// cancelled first; the shared repository enforces that guard.
  Future<void> removeServer(String sourceId) async {
    await connections.remove(sourceId);
    invalidateReachability();
  }

  Future<bool> isReachable(MediaSource source) =>
      connections.isReachable(source);

  void refreshReachability() => invalidateReachability();
}

class IosLibrarySelectionResult {
  const IosLibrarySelectionResult({
    required this.source,
    required this.scopeChanged,
  });
  final MediaSource source;
  final bool scopeChanged;
}

final iosServerBackendProvider = Provider<IosServerBackend>((ref) {
  return IosServerBackend(
    connections: ref.watch(embyConnectionProvider),
    sources: ref.watch(sourceRepositoryProvider),
    scan: (sourceId) => ref.read(sourceScansProvider.notifier).scan(sourceId),
    cancelScan: (sourceId) =>
        ref.read(sourceScansProvider.notifier).cancel(sourceId),
    invalidateReachability: () => ref.invalidate(sourceReachabilityProvider),
  );
});

/// Remote sources visible on iOS. Local/URL/FTP sources are never created by
/// this platform, but filtering here keeps UI state platform-safe.
final iosRemoteSourcesProvider = FutureProvider<List<MediaSource>>((ref) async {
  final sources = await ref.watch(sourcesProvider.future);
  return [
    for (final source in sources)
      if (source.kind.isRemoteVideoSource) source,
  ];
});

/// Selectable library list for a remote source, shared by future iOS UI.
final iosSelectableLibrariesProvider = FutureProvider.autoDispose
    .family<List<EmbyLibrary>, String>(
      (ref, sourceId) =>
          ref.watch(iosServerBackendProvider).selectableLibraries(sourceId),
    );
