import 'dart:convert';

import '../../../domain/ftp_location.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_options.dart';
import '../../../platform/secure_credential_store.dart';
import '../../../sources/ftp/ftp_client.dart';
import '../../../sources/ftp/ftp_playback_proxy.dart';
import '../../../storage/credential_store.dart';
import 'emby_connection_repository.dart' show newEmbyIdentity;
import 'source_repository.dart';

class FtpFolder {
  const FtpFolder({required this.name, required this.address});
  final String name, address;
}

CredentialStore ftpCredentialStore(String id) =>
    SecureCredentialStore(key: 'io.github.user829304.reelnest.ftp.$id.v1');

Future<FtpCredentials> loadFtpCredentials(
  MediaSource source, {
  CredentialStore Function(String) stores = ftpCredentialStore,
}) async {
  try {
    final secret = await stores(source.id).read();
    final data = secret == null ? null : jsonDecode(secret);
    if (data is Map<String, dynamic> &&
        data['location'] == source.location &&
        data['credentials'] is String) {
      return FtpCredentials.decode(data['credentials'] as String);
    }
  } catch (_) {
    // An unreadable secret is equivalent to an unavailable login for this source.
  }
  throw const SourceFailure('FTP 登录凭据不可用，请重新添加此来源。');
}

Future<FtpPlaybackProxy> openIndexedFtpPlayback(
  MediaSource source,
  IndexedMedia item, {
  FtpClient client = const FtpClient(),
  CredentialStore Function(String) stores = ftpCredentialStore,
}) async {
  return FtpPlaybackProxy.open(
    FtpLocation.parse(source.location).file(item.identity.localId),
    await loadFtpCredentials(source, stores: stores),
    item.bytes,
    client: client,
  );
}

class FtpSourceRepository {
  FtpSourceRepository(
    this.sources,
    this.client, {
    this.stores = ftpCredentialStore,
  });
  final SourceRepository sources;
  final FtpClient client;
  final CredentialStore Function(String) stores;
  final _removing = <String>{};

  Future<FtpPlaybackProxy> openPlayback(
    MediaSource source,
    IndexedMedia item,
  ) => openIndexedFtpPlayback(source, item, client: client, stores: stores);

  Future<List<FtpFolder>> browse(
    String address, {
    String? username,
    String? password,
  }) async {
    final location = FtpLocation.parse(address);
    final entries = await client.list(
      location,
      FtpCredentials(username: username, password: password),
    );
    return [
      for (final entry in entries)
        if (entry.directory)
          FtpFolder(
            name: entry.name,
            address: location.child(entry.name, directory: true).uri.toString(),
          ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<MediaSource> add(
    String address, {
    String? username,
    String? password,
    SourceMediaType mediaType = SourceMediaType.auto,
    SourceOptions options = const SourceOptions.defaults(),
  }) async {
    if (mediaType == SourceMediaType.privateCollection ||
        mediaType == SourceMediaType.photo) {
      throw const SourceFailure('请选择 FTP 来源的影视或音乐分类。');
    }
    final location = FtpLocation.parse(address);
    final account = FtpCredentials(username: username, password: password);
    await client.list(location, account);
    final id = newEmbyIdentity();
    final normalized = location.uri.toString();
    final store = stores(id);
    await store.write(
      jsonEncode({'location': normalized, 'credentials': account.encode()}),
    );
    try {
      final scheme = location.server.scheme.toUpperCase();
      return await sources.add(
        sourceId: id,
        kind: MediaSourceKind.ftp,
        name: '$scheme ${location.server.host}',
        location: normalized,
        mediaType: mediaType,
        options: SourceOptions.fromJson({
          ...options.toJson(),
          'preferMetadataWriteToSource':
              options.includeInMetadataFetch &&
              mediaType != SourceMediaType.music &&
              options.preferMetadataWriteToSource,
        }),
      );
    } catch (_) {
      final committed = await sources
          .sources(includeCounts: false)
          .then<bool?>(
            (entries) => entries.any((source) => source.id == id),
            onError: (Object _) => null,
          );
      if (committed == false) await store.clear().catchError((Object _) {});
      rethrow;
    }
  }

  Future<void> remove(String id) async {
    if (!_removing.add(id)) throw const SourceFailure('此 FTP 来源正在移除。');
    try {
      final source = await sources.source(id, includeCounts: false);
      if (source.kind != MediaSourceKind.ftp) {
        throw const SourceFailure('此来源不是 FTP 来源。');
      }
      final store = stores(id);
      final previous = await store.read();
      await store.clear();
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
}
