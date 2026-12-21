import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/media_source.dart';
import '../../platform/hidden_file_access.dart';

class LocalFileChange {
  const LocalFileChange(
    this.path, {
    this.fullScan = false,
    this.error,
    this.stack,
  });
  final String path;
  final bool fullScan;
  final Object? error;
  final StackTrace? stack;
}

abstract interface class FileChangeMonitor {
  bool get isActive;
  Future<void> close();
}

typedef FileChangeMonitorFactory = Future<FileChangeMonitor> Function(
  MediaSource source,
  void Function(LocalFileChange) onChange,
);

/// Dart uses ReadDirectoryChangesW/FSEvents on Windows/macOS. Linux inotify is
/// not recursive: subscribe each directory before enumerating its children and
/// rebuild that subscription tree whenever a structural event arrives.
class LocalFileMonitor implements FileChangeMonitor {
  LocalFileMonitor._(this.source, this.onChange, this._perDirectory);
  final MediaSource source;
  final void Function(LocalFileChange) onChange;
  final bool _perDirectory;
  final _subscriptions = <String, StreamSubscription<FileSystemEvent>>{};
  bool _closed = false, _refreshing = false, _refreshAgain = false;
  Timer? _reconnectTimer;

  @override
  bool get isActive => !_closed && _subscriptions.isNotEmpty;

  static Future<FileChangeMonitor> start(
    MediaSource source,
    void Function(LocalFileChange) onChange, {
    bool? perDirectory,
  }) async {
    // macOS FSEvents is recursive on local volumes, while SMB mounts can
    // omit nested changes from a recursive stream. Keep the NAS watcher tree
    // explicit so a reconnect can rebuild only the directories that exist.
    final monitor = LocalFileMonitor._(
      source,
      onChange,
      perDirectory ??
          Platform.isLinux ||
              (Platform.isMacOS && source.kind == MediaSourceKind.mountedNas),
    );
    try {
      await monitor._refresh();
      return monitor;
    } catch (_) {
      await monitor.close();
      rethrow;
    }
  }

  void _watch(String path) {
    if (_closed || _subscriptions.containsKey(path)) return;
    _subscriptions[path] = Directory(path)
        .watch(recursive: source.recursive && !_perDirectory)
        .listen(
          (event) {
            if (_closed) return;
            final structural =
                event.isDirectory || p.equals(event.path, source.location);
            final rootMissing =
                structural && !_directoryExistsSync(source.location);
            if (rootMissing) _dropSubscriptions();
            onChange(LocalFileChange(event.path, fullScan: structural));
            if (event is FileSystemMoveEvent && event.destination != null) {
              onChange(
                LocalFileChange(event.destination!, fullScan: structural),
              );
            }
            if (_perDirectory && structural && !rootMissing) {
              unawaited(
                _refresh().catchError((Object error, StackTrace stack) {
                  if (!_closed) {
                    onChange(
                      LocalFileChange(
                        source.location,
                        fullScan: true,
                        error: error,
                        stack: stack,
                      ),
                    );
                    _scheduleReconnect(force: true);
                  }
                }),
              );
            } else if (rootMissing) {
              _scheduleReconnect(force: true);
            }
          },
          onError: (Object error, StackTrace stack) {
            if (!_closed) {
              _dropSubscriptions();
              onChange(
                LocalFileChange(
                  source.location,
                  fullScan: true,
                  error: error,
                  stack: stack,
                ),
              );
              _scheduleReconnect(force: true);
            }
          },
          onDone: () {
            // Root deletion, buffer overflow or an interrupted native watcher:
            // request a guarded full scan rather than treating the index as empty.
            if (!_closed) {
              // A directory stream can finish without sending an event for
              // every nested subscription. Drop the whole watcher tree so a
              // missing mount cannot remain active through stale children.
              _dropSubscriptions();
              onChange(LocalFileChange(source.location, fullScan: true));
              _scheduleReconnect(force: true);
            }
          },
        );
  }

  Future<void> _refresh() async {
    if (_closed) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        final pending = [source.location];
        final desired = <String>{};
        while (!_closed && pending.isNotEmpty) {
          final path = pending.removeLast();
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.directory) {
            continue;
          }
          if (_closed) return;
          desired.add(path);
          _watch(path);
          if (_perDirectory && source.recursive) {
            final children = await Directory(path)
                .list(followLinks: false)
                .where((entity) => entity is Directory)
                .cast<Directory>()
                .toList();
            if (_closed) return;
            final hidden = source.ignoreHidden
                ? await _hiddenDirectories(children)
                : const <String>{};
            if (_closed) return;
            pending.addAll(
              children
                  .where((entity) => !hidden.contains(entity.path))
                  .map((entity) => entity.path),
            );
          }
        }
        for (final path in _subscriptions.keys.toList()) {
          if (!desired.contains(path)) {
            await _subscriptions.remove(path)?.cancel();
          }
        }
        if (_subscriptions.isNotEmpty) {
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
        } else if (!_closed) {
          _scheduleReconnect();
        }
      } while (_refreshAgain && !_closed);
    } finally {
      _refreshing = false;
    }
  }

  void _scheduleReconnect({bool force = false}) {
    if (_closed ||
        (!force && _subscriptions.isNotEmpty) ||
        _reconnectTimer != null) {
      return;
    }
    _reconnectTimer = Timer(const Duration(milliseconds: 500), () {
      _reconnectTimer = null;
      if (_closed) return;
      unawaited(
        _refresh().catchError((Object error, StackTrace stack) {
          if (!_closed) {
            onChange(
              LocalFileChange(
                source.location,
                fullScan: true,
                error: error,
                stack: stack,
              ),
            );
            _scheduleReconnect();
          }
        }),
      );
    });
  }

  void _dropSubscriptions() {
    final subscriptions = _subscriptions.values.toList();
    _subscriptions.clear();
    unawaited(
      Future.wait(subscriptions.map((subscription) => subscription.cancel())),
    );
  }

  bool _directoryExistsSync(String path) {
    try {
      return FileSystemEntity.typeSync(path, followLinks: false) ==
          FileSystemEntityType.directory;
    } on FileSystemException {
      return false;
    }
  }

  Future<Set<String>> _hiddenDirectories(List<Directory> children) async {
    final paths = children.map((entity) => entity.path).toList();
    try {
      return await hiddenFilePaths(paths);
    } on FileSystemException catch (error) {
      // A mounted NAS can remove a directory between list() and getattrlist.
      // Ignore that one vanished entry while preserving permission and other
      // I/O failures for the caller to report and retry.
      final missing =
          error.path != null &&
          await FileSystemEntity.type(error.path!, followLinks: false) ==
              FileSystemEntityType.notFound;
      if (!missing) rethrow;
      return {
        for (final path in paths)
          if (p.basename(path).startsWith('.')) path,
      };
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final subscriptions = _subscriptions.values.toList();
    _subscriptions.clear();
    await Future.wait(
      subscriptions.map((subscription) => subscription.cancel()),
    );
  }
}
