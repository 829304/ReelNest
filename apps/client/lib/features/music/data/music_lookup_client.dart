import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../api/http_observability.dart';
import '../../../player/playback_diagnostics.dart';
import '../domain/music_lookup.dart';

abstract interface class MusicLookupClient {
  factory MusicLookupClient({HttpClient Function()? createHttpClient}) =
      _HttpMusicLookupClient;

  Future<List<MusicLookupCandidate>> search(
    MusicLookupProvider provider,
    MusicLookupQuery query, {
    ScanCancellation? cancellation,
  });
}

/// Optional lifecycle implemented by the production HTTP client. Keeping this
/// separate preserves lightweight test doubles and callers that provide their
/// own lookup implementation.
abstract interface class MusicLookupClientLifecycle {
  void close();
}

abstract interface class MusicLookupArtworkClient {
  Future<Uint8List?> fetchArtwork(Uri uri, {ScanCancellation? cancellation});
}

class _HttpMusicLookupClient
    implements
        MusicLookupClient,
        MusicLookupArtworkClient,
        MusicLookupClientLifecycle,
        HttpTelemetryClient {
  _HttpMusicLookupClient({HttpClient Function()? createHttpClient})
    : _http = (createHttpClient ?? HttpClient.new)()
        ..connectionTimeout = _timeout;

  static const _timeout = Duration(seconds: 12);
  static const _maxBytes = 2 * 1024 * 1024;
  static const _maxArtworkBytes = 4 * 1024 * 1024;
  static const _limit = 12;
  static const _userAgent = 'ReelNest/0.1 (https://github.com/829304/ReelNest)';

  final HttpClient _http;
  @override
  final httpTelemetry = HttpRequestTelemetry();
  final _musicBrainzQueue = SerialTaskQueue();
  final _sinceMusicBrainzRequest = Stopwatch();
  final _jsonCache = <String, _ConditionalJson>{};
  bool _closed = false;

  @override
  void close() {
    if (_closed) return;
    PlaybackDiagnostics().recordHttpTelemetry(
      'music_lookup',
      httpTelemetry.snapshot(),
    );
    _closed = true;
    _jsonCache.clear();
    _http.close(force: true);
  }

  @override
  Future<List<MusicLookupCandidate>> search(
    MusicLookupProvider provider,
    MusicLookupQuery query, {
    ScanCancellation? cancellation,
  }) async {
    if (_closed) throw const MusicLookupFailure('音乐资料客户端已关闭。');
    cancellation?.check();
    final title = _queryField(query.title);
    final artist = _queryField(query.artist);
    final album = _queryField(query.album);
    if (title == null) throw const MusicLookupFailure('请输入要查询的歌曲名。');

    final uri = switch (provider) {
      MusicLookupProvider.musicBrainz => Uri.https(
        'musicbrainz.org',
        '/ws/2/recording',
        {
          'query': [
            'recording:${_phrase(title)}',
            if (artist != null) 'artist:${_phrase(artist)}',
            if (album != null) 'release:${_phrase(album)}',
          ].join(' AND '),
          'fmt': 'json',
          'limit': '$_limit',
        },
      ),
      MusicLookupProvider.iTunes => Uri.https('itunes.apple.com', '/search', {
        'term': [title, ?artist, ?album].join(' '),
        'media': 'music',
        'entity': 'song',
        'limit': '$_limit',
      }),
      MusicLookupProvider.lrclib => Uri.https('lrclib.net', '/api/search', {
        'track_name': title,
        'artist_name': ?artist,
        'album_name': ?album,
      }),
    };

    final response = provider == MusicLookupProvider.musicBrainz
        ? await awaitWithCancellation(
            cancellation,
            () => _musicBrainzQueue.run(() async {
              cancellation?.check();
              final remaining =
                  const Duration(seconds: 1) - _sinceMusicBrainzRequest.elapsed;
              if (_sinceMusicBrainzRequest.isRunning &&
                  remaining > Duration.zero) {
                await awaitWithCancellation(
                  cancellation,
                  () => Future<void>.delayed(remaining),
                );
              }
              cancellation?.check();
              _sinceMusicBrainzRequest
                ..reset()
                ..start();
              return _get(uri, provider, cancellation);
            }),
          )
        : await _get(uri, provider, cancellation);
    final rows = switch (provider) {
      MusicLookupProvider.musicBrainz => _object(response)?['recordings'],
      MusicLookupProvider.iTunes => _object(response)?['results'],
      MusicLookupProvider.lrclib => response,
    };
    if (rows is! List) throw const MusicLookupFailure('在线服务返回的数据格式无效。');

    final candidates = <String, MusicLookupCandidate>{};
    for (final row in rows) {
      final object = _object(row);
      if (object == null) continue;
      final match = switch (provider) {
        MusicLookupProvider.musicBrainz => _musicBrainz(object, album),
        MusicLookupProvider.iTunes => _iTunes(object),
        MusicLookupProvider.lrclib => _lrclib(object),
      };
      if (match == null) continue;
      candidates.putIfAbsent(match.id, () => match);
      if (candidates.length == _limit) break;
    }
    return List.unmodifiable(candidates.values);
  }

  @override
  Future<Uint8List?> fetchArtwork(
    Uri uri, {
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    if (_closed) throw const MusicLookupFailure('音乐资料客户端已关闭。');
    final archive = uri.host == 'coverartarchive.org';
    var target = _verifiedArtworkUri(uri, archive: archive);
    if (target == null) throw const MusicLookupFailure('封面地址无效。');

    HttpClientRequest? active;
    Future<Uint8List?> read() async {
      for (var remaining = 4; remaining >= 0; remaining--) {
        cancellation?.check();
        final trace = httpTelemetry.start(target!);
        final request = active = await _http.getUrl(target!);
        trace.requestReady();
        request.followRedirects = false;
        request.headers
          ..set(HttpHeaders.acceptHeader, 'image/jpeg, image/png, image/webp')
          ..set(HttpHeaders.userAgentHeader, _userAgent);
        final response = await request.close();
        trace.response(response);
        if (response.statusCode == HttpStatus.notFound) return null;
        if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          final next = location == null ? null : target!.resolve(location);
          target = _verifiedArtworkUri(
            next,
            archive: archive,
            allowArchiveMirror: true,
          );
          await response.listen((_) {}).cancel();
          active = null;
          if (target != null && remaining > 0) continue;
          throw const MusicLookupFailure('封面重定向地址无效。');
        }
        if (response.statusCode != HttpStatus.ok) {
          throw const MusicLookupFailure('封面下载失败，请稍后重试。');
        }
        final bytes = BytesBuilder(copy: false);
        if (response.contentLength > _maxArtworkBytes) {
          throw const MusicLookupFailure('封面文件过大。');
        }
        await for (final chunk in response) {
          trace.bytes(chunk.length);
          if (bytes.length + chunk.length > _maxArtworkBytes) {
            throw const MusicLookupFailure('封面文件过大。');
          }
          bytes.add(chunk);
        }
        final result = bytes.takeBytes();
        active = null;
        return result;
      }
      throw const MusicLookupFailure('封面重定向地址无效。');
    }

    try {
      final bytes = await awaitWithCancellation(
        cancellation,
        () => read().timeout(_timeout),
        onCancel: () => active?.abort(),
      );
      if (bytes == null) return null;
      await _validateArtwork(bytes);
      cancellation?.check();
      return bytes;
    } on TimeoutException {
      httpTelemetry.recordFailure(TimeoutException('music artwork timeout'));
      throw const MusicLookupFailure('封面下载超时，请重试。');
    } on IOException {
      httpTelemetry.recordFailure(
        const SocketException('music artwork failed'),
      );
      cancellation?.check();
      throw const MusicLookupFailure('无法连接封面服务，请检查网络后重试。');
    } on FormatException {
      throw const MusicLookupFailure('封面数据格式无效。');
    } finally {
      active?.abort();
    }
  }

  Future<Object?> _get(
    Uri uri,
    MusicLookupProvider provider,
    ScanCancellation? cancellation,
  ) async {
    cancellation?.check();
    if (_closed) throw const MusicLookupFailure('音乐资料客户端已关闭。');
    HttpClientRequest? active;
    final cached = _jsonCache[uri.toString()];
    Future<Object?> read() async {
      final trace = httpTelemetry.start(uri, conditional: cached != null);
      final request = active = await _http.getUrl(uri);
      trace.requestReady();
      request.followRedirects = false;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, _userAgent);
      if (cached?.etag case final value?) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, value);
      }
      if (cached?.lastModified case final value?) {
        request.headers.set(HttpHeaders.ifModifiedSinceHeader, value);
      }
      final response = await request.close();
      trace.response(response);
      if (response.statusCode == HttpStatus.notModified) {
        await response.drain<void>();
        if (cached == null) {
          throw const MusicLookupFailure('音乐服务返回了无缓存的 304 响应。');
        }
        return cached.value;
      }
      if (response.statusCode == HttpStatus.tooManyRequests ||
          response.statusCode == HttpStatus.serviceUnavailable) {
        throw MusicLookupFailure('${provider.label} 暂时繁忙，请稍后重试。');
      }
      if (response.statusCode != HttpStatus.ok) {
        throw MusicLookupFailure('${provider.label} 查询失败，请稍后重试。');
      }
      final bytes = BytesBuilder(copy: false);
      void checkSize(int size) {
        if (size > _maxBytes) throw const MusicLookupFailure('在线查询响应过大。');
      }

      checkSize(response.contentLength);
      await for (final chunk in response) {
        trace.bytes(chunk.length);
        checkSize(bytes.length + chunk.length);
        bytes.add(chunk);
      }
      final value = jsonDecode(utf8.decode(bytes.takeBytes()));
      _jsonCache[uri.toString()] = _ConditionalJson(
        value,
        response.headers.value(HttpHeaders.etagHeader),
        response.headers.value(HttpHeaders.lastModifiedHeader),
      );
      while (_jsonCache.length > 24) {
        _jsonCache.remove(_jsonCache.keys.first);
      }
      active = null;
      return value;
    }

    try {
      return await awaitWithCancellation(
        cancellation,
        () => read().timeout(_timeout),
        onCancel: () => active?.abort(),
      );
    } on TimeoutException {
      httpTelemetry.recordFailure(TimeoutException('music lookup timeout'));
      throw MusicLookupFailure('${provider.label} 查询超时，请重试。');
    } on IOException {
      httpTelemetry.recordFailure(const SocketException('music lookup failed'));
      cancellation?.check();
      throw MusicLookupFailure('无法连接 ${provider.label}，请检查网络后重试。');
    } on FormatException {
      throw const MusicLookupFailure('在线服务返回的数据格式无效。');
    } finally {
      active?.abort();
    }
  }
}

class _ConditionalJson {
  const _ConditionalJson(this.value, this.etag, this.lastModified);
  final Object? value;
  final String? etag;
  final String? lastModified;
}

Map<String, Object?>? _object(Object? value) =>
    value is Map<String, Object?> ? value : null;

Iterable<Map<String, Object?>> _objects(Object? value) =>
    value is List ? value.whereType<Map<String, Object?>>() : const [];

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _queryField(String? value) {
  final text = _text(value);
  if (text != null && text.length > 200) {
    throw const MusicLookupFailure('单项查询内容不能超过 200 个字符。');
  }
  return text;
}

String _phrase(String text) =>
    '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

int? _positiveInteger(Object? value) {
  final number = switch (value) {
    int value => value,
    String value => int.tryParse(value),
    _ => null,
  };
  return number != null && number > 0 ? number : null;
}

int? _year(Object? date) {
  final text = _text(date);
  if (text == null || text.length < 4) return null;
  return _positiveInteger(text.substring(0, 4));
}

Duration? _duration(Object? value, int unitsPerSecond) {
  if (value is! num ||
      !value.isFinite ||
      value <= 0 ||
      value > unitsPerSecond * 86400) {
    return null;
  }
  return Duration(milliseconds: (value * 1000 / unitsPerSecond).round());
}

MusicLookupCandidate? _musicBrainz(Map<String, Object?> row, String? album) {
  final id = _text(row['id']), title = _text(row['title']);
  if (id == null || title == null) return null;
  final releases = _objects(row['releases']);
  final release =
      releases
          .where(
            (release) =>
                _text(release['title'])?.toLowerCase() == album?.toLowerCase(),
          )
          .firstOrNull ??
      releases.firstOrNull;
  final artist = StringBuffer();
  for (final credit in _objects(row['artist-credit'])) {
    final name =
        _text(credit['name']) ?? _text(_object(credit['artist'])?['name']);
    if (name != null) {
      artist
        ..write(name)
        ..write(credit['joinphrase'] is String ? credit['joinphrase'] : ', ');
    }
  }
  final names = artist.toString().replaceFirst(RegExp(r',\s*$'), '');
  final styles = _styles(row['genres']) ?? _styles(row['tags']);
  final track = _objects(release?['media'])
      .expand((medium) => _objects(medium['tracks']))
      .firstOrNull;
  return MusicLookupCandidate(
    id: id,
    title: title,
    artist: _text(names),
    album: _text(release?['title']),
    genre: styles,
    year: _year(row['first-release-date']) ?? _year(release?['date']),
    trackNumber: _positiveInteger(track?['number']),
    duration: _duration(row['length'], 1000),
    artworkUri: _coverArtArchiveUri(_text(release?['id'])),
  );
}

String? _styles(Object? rows) {
  final sorted = _objects(rows).toList()
    ..sort(
      (a, b) => (_positiveInteger(b['count']) ?? 0).compareTo(
        _positiveInteger(a['count']) ?? 0,
      ),
    );
  final seen = <String>{};
  final names = [
    for (final row in sorted)
      if (_text(row['name']) case final name?
          when name.length >= 2 && seen.add(name.toLowerCase()))
        name,
  ].take(5).join(', ');
  return _text(names);
}

MusicLookupCandidate? _iTunes(Map<String, Object?> row) {
  final id = _positiveInteger(row['trackId']);
  final title = _text(row['trackName']);
  if (id == null || title == null || row['kind'] != 'song') return null;
  return MusicLookupCandidate(
    id: '$id',
    title: title,
    artist: _text(row['artistName']),
    album: _text(row['collectionName']),
    genre: _text(row['primaryGenreName']),
    year: _year(row['releaseDate']),
    trackNumber: _positiveInteger(row['trackNumber']),
    duration: _duration(row['trackTimeMillis'], 1000),
    artworkUri: _iTunesArtworkUri(_text(row['artworkUrl100'])),
  );
}

MusicLookupCandidate? _lrclib(Map<String, Object?> row) {
  final id = _positiveInteger(row['id']);
  final title = _text(row['trackName']) ?? _text(row['name']);
  final plain = _boundedLyrics(row['plainLyrics']);
  final synced = _boundedLyrics(row['syncedLyrics']);
  if (id == null ||
      title == null ||
      row['instrumental'] == true ||
      (plain == null && synced == null)) {
    return null;
  }
  return MusicLookupCandidate(
    id: '$id',
    title: title,
    artist: _text(row['artistName']),
    album: _text(row['albumName']),
    duration: _duration(row['duration'], 1),
    plainLyrics: plain,
    syncedLyrics: synced,
  );
}

final _releaseId = RegExp(
  r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  caseSensitive: false,
);

Uri? _coverArtArchiveUri(String? id) => id != null && _releaseId.hasMatch(id)
    ? Uri.https('coverartarchive.org', '/release/$id/front-500')
    : null;

Uri? _iTunesArtworkUri(String? value) {
  final uri = value == null
      ? null
      : Uri.tryParse(value.replaceFirst('100x100bb', '600x600bb'));
  return _verifiedArtworkUri(uri, archive: false);
}

Uri? _verifiedArtworkUri(
  Uri? uri, {
  required bool archive,
  bool allowArchiveMirror = false,
}) {
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  final host = uri.host;
  final allowed = archive
      ? host == 'coverartarchive.org' ||
            (allowArchiveMirror &&
                (host == 'archive.org' || host.endsWith('.archive.org')))
      : host.endsWith('.mzstatic.com') || host.endsWith('.itunes.apple.com');
  return allowed ? uri.replace(scheme: 'https').removeFragment() : null;
}

Future<void> _validateArtwork(Uint8List bytes) async {
  final png =
      bytes.length >= 8 &&
      bytes[0] == 137 &&
      bytes[1] == 80 &&
      bytes[2] == 78 &&
      bytes[3] == 71;
  final jpeg =
      bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255;
  final webp =
      bytes.length >= 12 &&
      String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
  if (!png && !jpeg && !webp) {
    throw const MusicLookupFailure('封面数据格式无效。');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width <= 0 ||
        descriptor.height <= 0 ||
        descriptor.width > 8192 ||
        descriptor.height > 8192 ||
        descriptor.width * descriptor.height > 32 * 1024 * 1024) {
      throw const MusicLookupFailure('封面尺寸过大。');
    }
    codec = await descriptor.instantiateCodec(
      targetWidth: descriptor.width.clamp(1, 128),
    );
    (await codec.getNextFrame()).image.dispose();
  } on MusicLookupFailure {
    rethrow;
  } catch (_) {
    throw const MusicLookupFailure('封面数据格式无效。');
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

String? _boundedLyrics(Object? value) {
  final text = _text(value);
  return text != null && text.length <= 256 * 1024 ? text : null;
}
