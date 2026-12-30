import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../application/async_tasks.dart';
import '../domain/media_source.dart';
import '../storage/runtime_storage_paths.dart';

/// One security scope per source revision per engine. Monitors, media_kit and
/// artwork decoders can keep reading after the initiating Dart call returns.
class MacosDirectoryGrants {
  MacosDirectoryGrants({Future<Directory> Function()? support})
    : _support = support ?? RuntimeStoragePaths.current.support;

  static const _channel = MethodChannel('reelnest/directory_access');
  static const _failure = SourceFailure('无法保存目录访问授权，请重新选择目录并检查权限。');
  final Future<Directory> Function() _support;
  final _queue = SerialTaskQueue();
  final _tokens = <String, String>{};
  final _offline = <String>{};
  bool _closed = false;

  static MacosDirectoryGrants? forCurrentPlatform() =>
      Platform.isMacOS ? MacosDirectoryGrants() : null;

  static bool appliesTo(MediaSourceKind kind) =>
      kind.isFileSource && kind != MediaSourceKind.networkDevice;

  // The database stores a revision and filesystem identity only. Backups
  // cannot transfer the bookmark itself or grant access to a different root.
  String _key(String id, String path, String accessIdentity) => sha256
      .convert(utf8.encode(jsonEncode([id, path, accessIdentity])))
      .toString();

  Future<File> _file(String key) async {
    final root = await _support();
    final directory = Directory(p.join(root.path, 'DirectoryBookmarks'));
    await directory.create(recursive: true);
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw _failure;
    }
    return File(p.join(directory.path, '$key.bookmark'));
  }

  Future<void> _publish(File file, Uint8List data) async {
    final staging = await file.parent.createTemp('.pending-');
    try {
      final temporary = File(p.join(staging.path, 'bookmark'));
      await temporary.writeAsBytes(data, flush: true);
      await temporary.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<void> _release(String? token) async {
    if (token == null) return;
    try {
      await _channel.invokeMethod<void>('release', {'token': token});
    } on Exception {
      // A detached engine also releases all its scopes on plugin teardown.
    }
  }

  Future<({String token, String identity, Uint8List bookmark})> _acquire(
    String path, {
    Uint8List? bookmark,
    String? expectedIdentity,
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      bookmark == null ? 'create' : 'restore',
      {
        'path': path,
        'bookmark': ?bookmark,
        'expectedIdentity': ?expectedIdentity,
      },
    );
    if (result
        case {
          'token': final String token,
          'identity': final String identity,
          'bookmark': final Uint8List data,
        }
        when token.isNotEmpty && identity.isNotEmpty && data.isNotEmpty) {
      return (token: token, identity: identity, bookmark: data);
    }
    if (result?['token'] case final String token) await _release(token);
    throw _failure;
  }

  /// Publish a fresh file before the SQLite commit. Even a reauthorization of
  /// the same directory must leave the previous revision usable on rollback.
  Future<String> create(String id, String path, String revision) =>
      _queue.run(() async {
        if (_closed) throw _failure;
        String? pending;
        try {
          final grant = await _acquire(path);
          pending = grant.token;
          final accessIdentity = '$revision:${grant.identity}';
          final key = _key(id, path, accessIdentity);
          await _publish(await _file(key), grant.bookmark);
          _tokens[key] = grant.token;
          return accessIdentity;
        } catch (error) {
          await _release(pending);
          if (error is PlatformException) {
            if (error.code == 'directory_identity_unavailable') {
              throw const SourceFailure('无法确认媒体目录所在卷或目录身份，请检查挂载状态后重新选择目录。');
            }
            if (error.code == 'directory_access_denied') {
              throw const SourceFailure('目录授权不可用，请检查挂载状态并重新选择目录。');
            }
          }
          throw _failure;
        }
      });

  /// Restore before exposing sources to consumers such as FileImage. Avoid
  /// retrying an offline drive on each metadata read; explicit probes retry.
  Future<void> restore(Iterable<MediaSource> sources) async {
    for (final source in sources) {
      final identity = source.accessIdentity;
      if (identity == null || !appliesTo(source.kind)) continue;
      final key = _key(source.id, source.location, identity);
      if (_tokens.containsKey(key) || _offline.contains(key)) continue;
      await _queue.run(() => _restore(source, key));
    }
  }

  Future<bool> _restore(MediaSource source, String key) async {
    if (_closed) return false;
    if (_tokens.containsKey(key)) return true;
    String? pending;
    try {
      final file = await _file(key);
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw _failure;
      }
      final data = await file.readAsBytes();
      final grant = await _acquire(
        source.location,
        bookmark: data,
        expectedIdentity: _identity(source),
      );
      pending = grant.token;
      if (grant.identity != _identity(source)) throw _failure;
      if (!listEquals(data, grant.bookmark)) {
        await _publish(file, grant.bookmark);
      }
      _tokens[key] = grant.token;
      _offline.remove(key);
      return true;
    } catch (_) {
      await _release(pending);
      _offline.add(key);
      return false;
    }
  }

  String _identity(MediaSource source) {
    final value = source.accessIdentity!;
    return value.substring(value.indexOf(':') + 1);
  }

  Future<bool> isCurrent(MediaSource source) => _queue.run(() async {
    if (source.accessIdentity == null || _closed) return false;
    final key = _key(source.id, source.location, source.accessIdentity!);
    if (!await _restore(source, key)) return false;
    try {
      final identity = await _channel.invokeMethod<String>('identity', {
        'path': source.location,
      });
      if (identity == _identity(source)) return true;
    } on Exception {
      // Unable to verify the mounted directory. Keep its bookmark and index.
    }
    await _release(_tokens.remove(key));
    _offline.add(key);
    return false;
  });

  Future<void> forget(String id, String path, String accessIdentity) =>
      _queue.run(() async {
        final key = _key(id, path, accessIdentity);
        _offline.remove(key);
        await _release(_tokens.remove(key));
        try {
          await (await _file(key)).delete();
        } on Exception {
          // Removal is post-commit. An orphan cannot match a new revision.
        }
      });

  Future<void> close() {
    _closed = true;
    return _queue.run(() async {
      for (final token in _tokens.values) {
        await _release(token);
      }
      _tokens.clear();
      _offline.clear();
    });
  }
}
