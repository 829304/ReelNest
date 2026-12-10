import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../domain/media_source.dart';
import '../../../domain/smb_location.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_options.dart';
import '../../../platform/windows_smb_connection.dart';
import '../../../storage/credential_store.dart';
import 'emby_connection_repository.dart' show newEmbyIdentity;
import 'source_repository.dart';

class NetworkDeviceRepository {
  NetworkDeviceRepository({
    required this.sources,
    required this.connectShare,
    required this.stores,
  });

  final SourceRepository sources;
  final SmbConnect connectShare;
  final CredentialStore Function(String id) stores;
  final _connecting = <String>{};
  final _reconnecting = <String, Future<void>>{};
  final _removing = <String>{};

  Future<String> connect(
    SmbLocation location, {
    String? username,
    String? password,
  }) async {
    final credentials = _SmbCredentials.fromInput(username, password);
    // Keep one request outstanding for a share. Never substitute a pending
    // connection using a different set of credentials for the current request.
    final key = location.shareRoot.toLowerCase();
    if (!_connecting.add(key)) {
      throw const SourceFailure('此共享正在连接，请稍后重试。');
    }
    final operation = Future<void>.sync(
      () => connectShare(
        location.shareRoot,
        username: credentials.username,
        password: credentials.password,
      ),
    );
    try {
      await operation.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw const SourceFailure('连接 SMB 共享超时，请检查网络后重试。'),
      );
      return location.directory;
    } finally {
      // WNet is synchronous inside the worker isolate. A UI timeout must
      // not allow a second request while Windows is still processing the first.
      unawaited(
        operation.then<void>(
          (_) {
            _connecting.remove(key);
          },
          onError: (Object _, StackTrace _) {
            _connecting.remove(key);
          },
        ),
      );
    }
  }

  Future<MediaSource> add(
    SmbLocation location, {
    required String directory,
    String? username,
    String? password,
    SourceMediaType mediaType = SourceMediaType.auto,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    final selected = SmbLocation.fromDirectory(directory);
    if (!location.contains(selected)) {
      throw const SourceFailure('请选择刚刚连接的 SMB 共享内的目录。');
    }
    final credentials = _SmbCredentials.fromInput(username, password);
    final id = newEmbyIdentity();
    final store = stores(id);
    final includeMetadata =
        mediaType != SourceMediaType.photo &&
        mediaType != SourceMediaType.homeVideo &&
        options.includeInMetadataFetch;
    // The source must never become visible without its matching credentials.
    await store.write(credentials.encode(selected.shareRoot));
    try {
      return await sources.add(
        sourceId: id,
        kind: MediaSourceKind.networkDevice,
        name: 'SMB ${selected.host}',
        location: selected.directory,
        mediaType: mediaType,
        options: SourceOptions.fromJson({
          ...options.toJson(),
          'includeInMetadataFetch': includeMetadata,
          'preferMetadataWriteToSource':
              includeMetadata && options.preferMetadataWriteToSource,
        }),
      );
    } catch (_) {
      // add() can commit before its final read. Preserve credentials for
      // a committed source, even if the read failed during shutdown.
      final exists = await sources
          .sources(includeCounts: false)
          .then<bool?>(
            (entries) => entries.any((entry) => entry.id == id),
            onError: (Object _) => null,
          );
      if (exists == false) {
        try {
          await store.clear();
        } catch (_) {
          // Keep the original add failure. Any leftover file is encrypted.
        }
      }
      rethrow;
    }
  }

  Future<void> reconnect(MediaSource requested) {
    if (_removing.contains(requested.id)) {
      return Future.error(const SourceFailure('网络媒体源正在移除。'));
    }
    return _reconnecting.putIfAbsent(
      requested.id,
      () => _reconnect(requested.id),
    );
  }

  Future<void> _reconnect(String id) async {
    try {
      final source = await sources.source(id, includeCounts: false);
      _requireDevice(source);
      if (await sources.isReachable(source)) return;
      final location = SmbLocation.fromDirectory(source.location);
      final credentials = _SmbCredentials.decode(
        await stores(source.id).read(),
        location.shareRoot,
      );
      await connect(
        location,
        username: credentials.username,
        password: credentials.password,
      );
      if (!await sources.isReachable(source)) {
        throw const SourceFailure('共享已连接，但原目录不可访问或卷标识已变化。原有索引已保留。');
      }
      sources.traceChanged();
    } finally {
      _reconnecting.remove(id);
    }
  }

  Future<void> remove(String id) async {
    if (_reconnecting.containsKey(id) || !_removing.add(id)) {
      throw const SourceFailure('此媒体源正在连接或移除，请稍后重试。');
    }
    try {
      _requireDevice(await sources.source(id, includeCounts: false));
      final store = stores(id);
      final previous = await store.read();
      try {
        await store.clear();
      } catch (_) {
        throw const SourceFailure('登录凭据清理失败，媒体源尚未移除。');
      }
      try {
        await sources.remove(id);
      } catch (_) {
        if (previous != null) await store.write(previous);
        rethrow;
      }
    } finally {
      _removing.remove(id);
    }
  }

  void _requireDevice(MediaSource source) {
    if (source.kind != MediaSourceKind.networkDevice) {
      throw const SourceFailure('此来源不是可重连的网络设备。');
    }
  }
}

@immutable
class _SmbCredentials {
  const _SmbCredentials(this.username, this.password);

  final String? username, password;

  factory _SmbCredentials.fromInput(String? name, String? secret) {
    if (name == null && secret == null) {
      return const _SmbCredentials(null, null);
    }
    final username = name?.trim();
    if (username == null ||
        username.isEmpty ||
        username.contains('\u0000') ||
        secret?.contains('\u0000') == true) {
      throw const SourceFailure('请输入有效的 SMB 登录账号。');
    }
    // A non-null empty password must not fall back to Windows defaults.
    return _SmbCredentials(username, secret ?? '');
  }

  String encode(String share) => jsonEncode({
    'share': share.toLowerCase(),
    'username': username,
    'password': password,
  });

  factory _SmbCredentials.decode(String? value, String share) {
    if (value != null) {
      try {
        final data = jsonDecode(value);
        if (data is Map<String, dynamic> &&
            data['share'] == share.toLowerCase()) {
          return _SmbCredentials.fromInput(
            data['username'] as String?,
            data['password'] as String?,
          );
        }
      } on Object {
        // Credential and parse exceptions can contain sensitive data.
      }
    }
    throw const SourceFailure('找不到此共享的有效凭据，请重新添加媒体源。');
  }
}
