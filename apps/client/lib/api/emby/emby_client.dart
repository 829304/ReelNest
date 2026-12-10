import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/media_source.dart';
import 'emby_item.dart';
import 'emby_playback.dart';
import 'emby_subtitle.dart';
import 'emby_detail.dart';
import 'emby_quality.dart';
import 'emby_download.dart';
import '../../domain/remote_media_metadata.dart';

typedef _ItemPageScope = (Uri, String, String?, bool, bool, bool, String?);

enum EmbyError {
  address,
  authentication,
  restricted,
  network,
  response,
  tooLarge,
}

class EmbyFailure extends SourceFailure {
  const EmbyFailure(this.kind, String message, {this.status}) : super(message);
  final EmbyError kind;
  final int? status;
}

Uri embyServerUri(String value) {
  final text = value.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'http://$text');
  if (text.isEmpty ||
      uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      RegExp(r'\s').hasMatch(text)) {
    throw const EmbyFailure(
      EmbyError.address,
      '请输入有效的服务器地址，例如 http://192.168.1.20:8096。',
    );
  }
  return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
}

class EmbySession {
  const EmbySession({
    required this.server,
    required this.username,
    required this.userId,
    required this.token,
    this.kind = MediaSourceKind.emby,
    this.serverIdentity,
  });
  final Uri server;
  final String username, userId, token;
  final MediaSourceKind kind;
  final String? serverIdentity;
  Map<String, dynamic> toJson() => {
    'server': server.toString(),
    'username': username,
    'userId': userId,
    'token': token,
    'kind': kind.name,
    'serverIdentity': serverIdentity,
  };
  factory EmbySession.fromJson(Map<String, dynamic> data) => EmbySession(
    server: embyServerUri(data['server'] as String),
    username: data['username'] as String,
    userId: _required(data['userId']),
    token: _required(data['token']),
    kind: _provider(data['kind']),
    serverIdentity: _serverIdentity(data),
  );
}

String? _serverIdentity(Map<String, dynamic> data) {
  if (data['kind'] != MediaSourceKind.plex.name) {
    return data['serverIdentity'] as String?;
  }
  final identity = _required(data['serverIdentity']);
  return identity;
}

MediaSourceKind _provider(Object? value) {
  final kind = value == null
      ? MediaSourceKind.emby
      : MediaSourceKind.values.byName(value as String);
  if (!kind.isRemoteVideoSource) throw const SourceFailure('无效的媒体服务器类型。');
  return kind;
}

String _required(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
  }
  return value;
}

class EmbyLibrary {
  const EmbyLibrary({
    required this.id,
    required this.name,
    this.collectionType,
  });
  final String id, name;
  final String? collectionType;
  String get typeLabel => switch (collectionType?.toLowerCase()) {
    'movies' => '电影',
    'tvshows' => '电视剧',
    'music' => '音乐',
    'photos' => '照片',
    'homevideos' => '其他视频',
    'boxsets' => '合集',
    'playlists' => '播放列表',
    'livetv' => '直播电视',
    _ => '媒体库',
  };
}

/// EmbyService's protocol only. Credentials/SQL/widgets belong to callers.
class EmbyClient {
  EmbyClient({
    required this.deviceId,
    HttpClient? http,
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 4 * 1024 * 1024,
    this.maxArtworkBytes = 24 * 1024 * 1024,
  }) : _http = http ?? HttpClient() {
    _http.connectionTimeout = timeout;
  }
  final String deviceId;
  final HttpClient _http;
  final Duration timeout;
  final int maxResponseBytes;
  final int maxArtworkBytes;
  // Learned page sizes are bounded, session-local and contain no credentials.
  final _itemPageLimits = <_ItemPageScope, int>{};
  String get userAgent => 'ReelNest/0.1.0 (${Platform.operatingSystem})';
  String _quote(String text) => text.replaceAll(RegExp(r'["\\\r\n]'), '_');
  String authorization([String? token]) =>
      'MediaBrowser Client="ReelNest", '
      'Device="${_quote(Platform.localHostname)}", DeviceId="${_quote(deviceId)}", '
      'Version="0.1.0"${token == null ? '' : ', Token="${_quote(token)}"'}';

  Future<EmbySession> authenticate(
    String server,
    String username,
    String password, {
    ScanCancellation? cancellation,
    MediaSourceKind kind = MediaSourceKind.emby,
  }) async {
    if (!kind.isEmbyCompatible) throw const SourceFailure('此媒体服务器类型尚未接入。');
    final base = embyServerUri(server);
    if (username.trim().isEmpty) throw const SourceFailure('请输入用户名。');
    final value = await _request(
      base,
      ['Users', 'AuthenticateByName'],
      method: 'POST',
      body: {'Username': username.trim(), 'Pw': password},
      kind: kind,
      cancellation: cancellation,
    );
    final user = value['User'];
    if (user is! Map) {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的用户信息。');
    }
    return EmbySession(
      server: base,
      username: user['Name'] is String
          ? user['Name'] as String
          : username.trim(),
      userId: _required(user['Id']),
      token: _required(value['AccessToken']),
      kind: kind,
    );
  }

  Future<List<EmbyLibrary>> libraries(
    EmbySession session, {
    ScanCancellation? cancellation,
  }) async {
    final value = await _request(
      session.server,
      session.kind == MediaSourceKind.jellyfin
          ? ['UserViews']
          : ['Users', session.userId, 'Views'],
      token: session.token,
      kind: session.kind,
      query: {
        if (session.kind == MediaSourceKind.jellyfin) 'UserId': session.userId,
      },
      cancellation: cancellation,
    );
    final items = value['Items'];
    if (items is! List) {
      throw const EmbyFailure(EmbyError.response, '媒体库列表响应无效。');
    }
    final result = <EmbyLibrary>[];
    final seen = <String>{};
    for (final raw in items) {
      if (raw is! Map) {
        throw const EmbyFailure(EmbyError.response, '媒体库列表响应无效。');
      }
      final id = _required(raw['Id']);
      final collection = raw['CollectionType'] as String?;
      if ((collection == null || collection.isEmpty) &&
          (raw['Type'] as String?)?.toLowerCase() != 'collectionfolder') {
        continue;
      }
      if (seen.add(id)) {
        result.add(
          EmbyLibrary(
            id: id,
            name: raw['Name'] is String ? raw['Name'] as String : '媒体库',
            collectionType: raw['CollectionType'] as String?,
          ),
        );
      }
    }
    return List.unmodifiable(result);
  }

  Future<void> validate(
    EmbySession session, {
    ScanCancellation? cancellation,
  }) async {
    await _request(
      session.server,
      ['Users', session.userId],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
    );
  }

  /// Protocol adapters may resolve a real file before preparing its live URL.
  Future<EmbyPlaybackResource> preparePlayback(
    EmbySession session,
    RemoteMediaMetadata item, {
    bool audio = false,
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
    ScanCancellation? cancellation,
  }) async {
    await validate(session, cancellation: cancellation);
    cancellation?.check();
    return playbackResource(
      session,
      item,
      audio: audio,
      quality: quality,
      start: start,
      playSessionId: playSessionId,
    );
  }

  EmbyPlaybackResource playbackResource(
    EmbySession session,
    RemoteMediaMetadata item, {
    bool audio = false,
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
  }) {
    if (!quality.original &&
        (quality.width == null ||
            quality.height == null ||
            quality.bitrate == null ||
            quality.width! <= 0 ||
            quality.height! <= 0 ||
            quality.bitrate! <= 0 ||
            audio)) {
      throw const SourceFailure('无效的视频画质。');
    }
    final container = item.container?.trim().toLowerCase();
    // A container is an extension, never an arbitrary server path.
    final extension =
        container != null && RegExp(r'^[a-z0-9]+$').hasMatch(container)
        ? '.$container'
        : '';
    return EmbyPlaybackResource(
      session.server.replace(
        pathSegments: [
          ...session.server.pathSegments.where((s) => s.isNotEmpty),
          audio ? 'Audio' : 'Videos',
          item.externalId,
          quality.original ? 'stream$extension' : 'stream.mp4',
        ],
        queryParameters: {
          'Static': quality.original ? 'true' : 'false',
          'DeviceId': deviceId,
          session.kind == MediaSourceKind.jellyfin ? 'ApiKey' : 'api_key':
              session.token,
          if (item.mediaSourceId?.isNotEmpty == true)
            'MediaSourceId': item.mediaSourceId!,
          if (!quality.original) ...{
            'PlaySessionId':
                playSessionId ??
                'ReelNest${DateTime.now().microsecondsSinceEpoch}',
            'VideoCodec': 'h264',
            'AudioCodec': 'aac',
            'AudioBitrate': '192000',
            'MaxAudioChannels': '2',
            'VideoBitrate': '${quality.bitrate}',
            'MaxStreamingBitrate': '${quality.bitrate! + 192000}',
            'MaxWidth': '${quality.width}',
            'MaxHeight': '${quality.height}',
            'TranscodingContainer': 'mp4',
            'TranscodingProtocol': 'http',
            if (start.inMilliseconds > 1000)
              'StartTimeTicks': '${start.inMicroseconds * 10}',
          },
        },
      ),
      item.mediaSourceId,
    );
  }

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
  }) async {
    await _requestBytes(
      session.server,
      [
        'Sessions',
        'Playing',
        if (phase == EmbyPlaybackPhase.progress) 'Progress',
        if (phase == EmbyPlaybackPhase.stopped) 'Stopped',
      ],
      method: 'POST',
      token: session.token,
      kind: session.kind,
      requestTimeout: const Duration(seconds: 5),
      cancellation: cancellation,
      body: {
        'ItemId': itemId,
        'MediaSourceId': ?mediaSourceId,
        'PlaySessionId': playSessionId,
        'PositionTicks': position.inMicroseconds.clamp(0, 1 << 53) * 10,
        if (duration > Duration.zero)
          'RunTimeTicks': duration.inMicroseconds * 10,
        'IsPaused': paused,
        'PlayMethod': transcoding ? 'Transcode' : 'DirectStream',
      },
    );
    // Emby normally responds with 204; do not attempt JSON decoding here.
  }

  Future<void> setUserFlag(
    EmbySession session,
    String itemId, {
    required bool favorite,
    required bool value,
  }) async {
    await _requestBytes(
      session.server,
      session.kind == MediaSourceKind.jellyfin
          ? [favorite ? 'UserFavoriteItems' : 'UserPlayedItems', itemId]
          : [
              'Users',
              session.userId,
              favorite ? 'FavoriteItems' : 'PlayedItems',
              itemId,
            ],
      method: value ? 'POST' : 'DELETE',
      token: session.token,
      kind: session.kind,
      query: {
        if (session.kind == MediaSourceKind.jellyfin) 'UserId': session.userId,
      },
    );
  }

  Future<EmbyDetail> detail(
    EmbySession session,
    String itemId, {
    String? mediaSourceId,
    ScanCancellation? cancellation,
  }) async => EmbyDetail.fromServer(
    await _request(
      session.server,
      session.kind == MediaSourceKind.jellyfin
          ? ['Items', itemId]
          : ['Users', session.userId, 'Items', itemId],
      token: session.token,
      kind: session.kind,
      query: {
        if (session.kind == MediaSourceKind.jellyfin) 'UserId': session.userId,
        'Fields': 'People,ProviderIds,Overview,Genres,BackdropImageTags,Studios,ProductionLocations,OfficialRating,Status,MediaSources,MediaStreams',
      },
      cancellation: cancellation,
    ),
    itemId,
    mediaSourceId: mediaSourceId,
  );

  Future<List<EmbySubtitle>> subtitles(
    EmbySession session,
    String itemId,
    String? mediaSourceId, {
    ScanCancellation? cancellation,
  }) async => EmbySubtitle.parse(
    await _request(
      session.server,
      session.kind == MediaSourceKind.jellyfin
          ? ['Items', itemId]
          : ['Users', session.userId, 'Items', itemId],
      token: session.token,
      kind: session.kind,
      query: {
        if (session.kind == MediaSourceKind.jellyfin) 'UserId': session.userId,
      },
      cancellation: cancellation,
    ),
    itemId,
    mediaSourceId,
  );

  Future<Uint8List> subtitle(
    EmbySession session,
    EmbySubtitle stream, {
    ScanCancellation? cancellation,
  }) {
    Uri? resource;
    if (stream.deliveryUrl?.trim().isNotEmpty == true) {
      // A relative delivery path belongs below the configured proxy prefix.
      // The normalized server URI intentionally has no trailing slash.
      resource = session.server
          .replace(path: '${session.server.path}/')
          .resolve(stream.deliveryUrl!);
      if (resource.origin != session.server.origin ||
          resource.userInfo.isNotEmpty) {
        throw const EmbyFailure(EmbyError.address, '字幕地址不属于当前服务器。');
      }
      resource = resource.replace(
        queryParameters: {
          for (final entry in resource.queryParameters.entries)
            if (!{'api_key', 'apikey'}.contains(entry.key.toLowerCase()))
              entry.key: entry.value,
        },
      );
    } else if (stream.mediaSourceId == null) {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的字幕地址。');
    }
    return _requestBytes(
      session.server,
      [
        'Videos',
        stream.itemId,
        stream.mediaSourceId ?? '',
        'Subtitles',
        '${stream.index}',
        'Stream.${stream.extension}',
      ],
      resource: resource,
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
      maxBytes: 8 * 1024 * 1024,
    );
  }

  Future<EmbyItemPage> itemPage(
    EmbySession session, {
    String? parentId,
    required int start,
    int limit = 300,
    bool videosOnly = false,
    bool episodesOnly = false,
    String? personKey,
    ScanCancellation? cancellation,
  }) => _itemPage(
    session,
    parentId: parentId,
    start: start,
    limit: limit,
    videosOnly: videosOnly,
    episodesOnly: episodesOnly,
    personKey: personKey,
    cancellation: cancellation,
  );

  Future<EmbyItemPage> musicPage(
    EmbySession session, {
    required String? parentId,
    required int start,
    ScanCancellation? cancellation,
  }) => _itemPage(
    session,
    parentId: parentId,
    start: start,
    limit: 160,
    audioOnly: true,
    cancellation: cancellation,
  );

  Future<EmbyItemPage> _itemPage(
    EmbySession session, {
    String? parentId,
    required int start,
    required int limit,
    bool videosOnly = false,
    bool episodesOnly = false,
    bool audioOnly = false,
    String? personKey,
    ScanCancellation? cancellation,
  }) async {
    if (limit <= 0 || start < 0) {
      throw ArgumentError('Invalid media server pagination');
    }
    final scope = (
      session.server,
      session.userId,
      parentId,
      videosOnly,
      episodesOnly,
      audioOnly,
      personKey,
    );
    final remembered = _itemPageLimits[scope];
    var pageLimit = remembered != null && remembered < limit
        ? remembered
        : limit;
    var resized = false;
    while (true) {
      cancellation?.check();
      try {
        final result = EmbyItemPage.fromJson(
          await _request(
            session.server,
            session.kind == MediaSourceKind.jellyfin
                ? ['Items']
                : ['Users', session.userId, 'Items'],
            token: session.token,
            kind: session.kind,
            cancellation: cancellation,
            query: {
              if (session.kind == MediaSourceKind.jellyfin)
                'UserId': session.userId,
              'Recursive': 'true',
              'IncludeItemTypes': audioOnly
                  ? 'Audio'
                  : episodesOnly
                  ? 'Episode'
                  : videosOnly
                  ? personKey == null
                        ? 'Movie,Series'
                        : 'Movie,Series,Episode'
                  : 'Movie,Series,Episode,Audio',
              if (videosOnly || audioOnly) 'SortBy': 'SortName',
              if (videosOnly || audioOnly) 'SortOrder': 'Ascending',
              if (personKey != null && !personKey.startsWith('name:'))
                'PersonIds': personKey,
              if (personKey != null && personKey.startsWith('name:'))
                'Person': personKey.substring(5),
              'Fields': audioOnly
                  ? 'ProductionYear,RunTimeTicks,IndexNumber,ParentIndexNumber,UserData,ImageTags,MediaSources,Genres'
                  : videosOnly
                  ? 'OriginalTitle,Overview,ProductionYear,RunTimeTicks,ParentId,SeriesId,SeriesName,IndexNumber,ParentIndexNumber,CommunityRating,UserData,ImageTags,BackdropImageTags,ProviderIds,Genres'
                  : 'OriginalTitle,Overview,ProductionYear,RunTimeTicks,ParentId,SeriesId,SeriesName,IndexNumber,ParentIndexNumber,CommunityRating,UserData,ImageTags,BackdropImageTags,MediaSources,ProviderIds,Genres',
              'StartIndex': '$start',
              'Limit': '$pageLimit',
              'ParentId': ?parentId,
            },
          ),
        );
        cancellation?.check();
        if (resized) {
          final previous = _itemPageLimits[scope];
          if (previous == null || pageLimit < previous) {
            _itemPageLimits[scope] = pageLimit;
          }
          while (_itemPageLimits.length > 64) {
            _itemPageLimits.remove(_itemPageLimits.keys.first);
          }
        }
        return result;
      } on EmbyFailure catch (failure) {
        if (failure.kind != EmbyError.tooLarge) rethrow;
        cancellation?.check();
        if (pageLimit == 1) {
          throw const EmbyFailure(
            EmbyError.tooLarge,
            '媒体分页已缩小至 1 条，但响应仍超过安全读取上限，已保留现有索引。',
          );
        }
        // Retry the same StartIndex, preserving all fields and total checks.
        // The caller advances by the number of items actually returned.
        pageLimit = (pageLimit ~/ 2).clamp(1, pageLimit - 1);
        resized = true;
      }
    }
  }

  Future<Uint8List> artwork(
    EmbySession session,
    String itemId, {
    bool backdrop = false,
    int index = 0,
    int? maxWidth,
    ScanCancellation? cancellation,
  }) => _requestBytes(
    session.server,
    [
      'Items',
      itemId,
      'Images',
      backdrop ? 'Backdrop' : 'Primary',
      if (backdrop) '$index',
    ],
    token: session.token,
    kind: session.kind,
    cancellation: cancellation,
    maxBytes: maxArtworkBytes,
    query: {
      'maxWidth': '${(maxWidth ?? (backdrop ? 1280 : 700)).clamp(1, 2048)}',
      'quality': '90',
    },
  );

  Future<Map<String, dynamic>> _request(
    Uri base,
    List<String> path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    String? token,
    Map<String, String> query = const {},
    ScanCancellation? cancellation,
    MediaSourceKind kind = MediaSourceKind.emby,
  }) async {
    final bytes = await _requestBytes(
      base,
      path,
      method: method,
      body: body,
      token: token,
      query: query,
      cancellation: cancellation,
      kind: kind,
    );
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) throw const FormatException();
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
    } on TypeError {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
    }
  }

  Future<Uint8List> _requestBytes(
    Uri base,
    List<String> path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    String? token,
    Map<String, String> query = const {},
    ScanCancellation? cancellation,
    int? maxBytes,
    Duration? requestTimeout,
    Uri? resource,
    MediaSourceKind kind = MediaSourceKind.emby,
  }) async {
    cancellation?.check();
    HttpClientRequest? active;
    StreamIterator<List<int>>? activeBody;
    final cancelled = Completer<Uint8List>();
    var expired = false;
    final unlisten = cancellation?.listen(() {
      expired = true;
      active?.abort();
      unawaited(activeBody?.cancel());
      if (!cancelled.isCompleted) {
        cancelled.completeError(const ScanCancelled());
      }
    });
    Future<Uint8List> send() async {
      var uri =
          resource?.replace(
            queryParameters: {
              ...resource.queryParameters,
              if (kind == MediaSourceKind.emby) 'api_key': ?token,
            },
          ) ??
          base.replace(
            pathSegments: [
              ...base.pathSegments.where((s) => s.isNotEmpty),
              ...path,
            ],
            queryParameters: {
              ...query,
              if (kind == MediaSourceKind.emby) 'api_key': ?token,
            },
          );
      for (var attempt = 0; attempt < 6; attempt++) {
        final request = active = await _http.openUrl(method, uri);
        if (expired) {
          request.abort();
          cancellation?.check();
          throw const EmbyFailure(EmbyError.network, '连接已超时。');
        }
        cancellation?.check();
        request.followRedirects = false;
        request.headers.set(
          kind == MediaSourceKind.jellyfin
              ? HttpHeaders.authorizationHeader
              : 'X-Emby-Authorization',
          authorization(token),
        );
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        request.headers.contentType = ContentType.json;
        if (body != null) request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close();
        if (expired) {
          await response.take(0).drain<void>();
          cancellation?.check();
          throw const EmbyFailure(EmbyError.network, '连接已超时。');
        }
        if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null) {
            throw const EmbyFailure(EmbyError.response, '服务器重定向无效。');
          }
          final next = uri.resolve(location);
          // Never forward a password/token to another origin or downgrade TLS.
          if (next.origin != uri.origin || next.userInfo.isNotEmpty) {
            throw const EmbyFailure(
              EmbyError.address,
              '服务器地址发生跨站跳转，请填写最终服务器地址后重试。',
            );
          }
          await response.take(0).drain<void>();
          uri = next;
          if (response.statusCode == 303 ||
              ([301, 302].contains(response.statusCode) && method == 'POST')) {
            method = 'GET';
            body = null;
          }
          continue;
        }
        final bytes = BytesBuilder(copy: false);
        final limit = response.statusCode >= 200 && response.statusCode < 300
            ? maxBytes ?? maxResponseBytes
            : 8192;
        if (response.statusCode >= 200 &&
            response.statusCode < 300 &&
            response.contentLength > limit) {
          request.abort();
          // abort() cannot close a response whose headers already completed
          // the request Future. Cancel its unread body before the next page.
          await response.take(0).drain<void>();
          throw const EmbyFailure(EmbyError.tooLarge, '服务器返回的数据超过本次安全读取上限。');
        }
        final reader = activeBody = StreamIterator<List<int>>(response);
        while (await reader.moveNext()) {
          final chunk = reader.current;
          cancellation?.check();
          if (bytes.length + chunk.length > limit) {
            request.abort();
            if (response.statusCode >= 200 && response.statusCode < 300) {
              throw const EmbyFailure(
                EmbyError.tooLarge,
                '服务器返回的数据超过本次安全读取上限。',
              );
            }
            bytes.add(
              chunk.take((limit - bytes.length).clamp(0, limit)).toList(),
            );
            break;
          }
          bytes.add(chunk);
        }
        cancellation?.check();
        final collected = bytes.takeBytes();
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return collected;
        }
        final text = utf8.decode(
          collected,
          allowMalformed:
              response.statusCode < 200 || response.statusCode >= 300,
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final lower = text.toLowerCase();
          final restricted =
              response.statusCode == 403 ||
              response.statusCode == 451 ||
              (response.headers.contentType?.mimeType == 'text/html') ||
              lower.contains('<html') ||
              [
                'whitelist',
                'not whitelisted',
                'unsupported client',
                'unsupported device',
                'forbidden',
                'access denied',
                'not allowed',
                'client blocked',
                'blocked client',
              ].any(lower.contains);
          if (restricted) {
            throw EmbyFailure(
              EmbyError.restricted,
              '该服务器可能限制第三方客户端接入。请联系管理员将 ReelNest 加入白名单。',
              status: response.statusCode,
            );
          }
          if (response.statusCode == 401) {
            throw const EmbyFailure(
              EmbyError.authentication,
              '远程媒体库登录已失效或用户名、密码不正确，需要重新认证。',
              status: 401,
            );
          }
          throw EmbyFailure(
            EmbyError.response,
            '远程媒体库请求失败（HTTP ${response.statusCode}）。',
            status: response.statusCode,
          );
        }
      }
      throw const EmbyFailure(EmbyError.response, '服务器重定向次数过多。');
    }

    try {
      return await Future.any([
        send(),
        if (cancellation != null) cancelled.future,
      ]).timeout(
        requestTimeout ?? timeout,
        onTimeout: () {
          expired = true;
          active?.abort();
          throw const EmbyFailure(EmbyError.network, '连接超时，请检查服务器地址和网络后重试。');
        },
      );
    } on ScanCancelled {
      active?.abort();
      rethrow;
    } on SourceFailure {
      rethrow;
    } on FormatException {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
    } on TypeError {
      throw const EmbyFailure(EmbyError.response, '服务器没有返回有效的媒体服务器数据。');
    } catch (_) {
      active?.abort();
      cancellation?.check();
      throw const EmbyFailure(EmbyError.network, '无法连接服务器，请检查地址和网络后重试。');
    } finally {
      expired = true;
      unawaited(activeBody?.cancel());
      unlisten?.call();
    }
  }

  void close() {
    _itemPageLimits.clear();
    _http.close(force: true);
  }

  Future<EmbyDownloadProgress> download(
    EmbyPlaybackResource resource,
    File destination,
    ScanCancellation cancellation, {
    String? etag,
    void Function(EmbyDownloadProgress)? onProgress,
  }) => streamEmbyDownload(
    _http,
    resource.uri,
    destination,
    cancellation,
    etag: etag,
    onProgress: onProgress,
  );
}
