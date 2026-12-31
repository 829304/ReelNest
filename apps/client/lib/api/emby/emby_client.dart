import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/media_source.dart';
import '../http_observability.dart';
import '../../player/playback_diagnostics.dart';
import '../remote_media_client.dart';
import '../remote_media_models.dart';
import '../remote_response_reader.dart';
import 'emby_item.dart';
import 'emby_playback.dart';
import 'emby_subtitle.dart';
import 'emby_detail.dart';
import 'emby_season.dart';
import 'emby_quality.dart';
import '../remote_download.dart';
import '../../domain/remote_media_metadata.dart';

export '../remote_media_models.dart' hide requireRemoteText;

typedef _ItemPageScope = (Uri, String, String?, bool, bool, bool, String?);

/// EmbyService's protocol only. Credentials/SQL/widgets belong to callers.
class EmbyClient implements RemoteMediaClient, HttpTelemetryClient {
  EmbyClient({
    required this.deviceId,
    this.deviceName,
    HttpClient? http,
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 4 * 1024 * 1024,
    this.maxArtworkBytes = 24 * 1024 * 1024,
  }) : _http = http ?? HttpClient() {
    _http.connectionTimeout = timeout;
  }
  final String deviceId;
  final String? deviceName;
  final HttpClient _http;
  @override
  final httpTelemetry = HttpRequestTelemetry();
  final Duration timeout;
  final int maxResponseBytes;
  final int maxArtworkBytes;
  var _closed = false;
  // Learned page sizes are bounded, session-local and contain no credentials.
  final _itemPageLimits = <_ItemPageScope, int>{};
  String get userAgent => 'ReelNest/0.1.0 (${Platform.operatingSystem})';
  String _quote(String text) =>
      text.replaceAll(RegExp(r'["\\\x00-\x1f\x7f]'), '_');
  // Dart HTTP only accepts ASCII header values. Keep ordinary host names
  // unchanged and encode localized device names as a single URI component.
  String get _deviceHeader {
    final name = _quote(deviceName ?? Platform.localHostname);
    return name.codeUnits.any((c) => c > 127)
        ? Uri.encodeComponent(name)
        : name;
  }

  String authorization([String? token]) =>
      'MediaBrowser Client="ReelNest", '
      'Device="$_deviceHeader", DeviceId="${_quote(deviceId)}", '
      'Version="0.1.0"${token == null ? '' : ', Token="${_quote(token)}"'}';

  @override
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
      policy: const RemoteMediaPolicy().updated(user['Policy']),
      server: base,
      username: user['Name'] is String
          ? user['Name'] as String
          : username.trim(),
      userId: requireRemoteText(user['Id']),
      token: requireRemoteText(value['AccessToken']),
      kind: kind,
    );
  }

  @override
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
      final id = requireRemoteText(raw['Id']);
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

  @override
  Future<RemoteMediaPolicy> validate(
    EmbySession session, {
    ScanCancellation? cancellation,
  }) async {
    final user = await _request(
      session.server,
      ['Users', session.userId],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
    );
    if (user['Id'] != null && user['Id'] != session.userId) {
      throw const EmbyFailure(EmbyError.restricted, '账号身份不匹配，请重新认证。');
    }
    return session.policy.updated(user['Policy']);
  }

  /// Protocol adapters may resolve a real file before preparing its live URL.
  @override
  Future<EmbyPlaybackResource> preparePlayback(
    EmbySession session,
    RemoteMediaMetadata item, {
    bool audio = false,
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
    ScanCancellation? cancellation,
  }) async {
    final policy = await validate(session, cancellation: cancellation);
    cancellation?.check();
    return playbackResource(
      session,
      item,
      policy: policy,
      audio: audio,
      quality: quality,
      start: start,
      playSessionId: playSessionId,
    );
  }

  EmbyPlaybackResource playbackResource(
    EmbySession session,
    RemoteMediaMetadata item, {
    RemoteMediaPolicy? policy,
    bool audio = false,
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
  }) {
    final permissions = policy ?? session.policy;
    permissions.requireAccess(transcode: !quality.original);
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
      policy: permissions,
    );
  }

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

  @override
  Future<void> setUserFlag(
    EmbySession session,
    String itemId, {
    required bool favorite,
    required bool value,
    ScanCancellation? cancellation,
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
      cancellation: cancellation,
    );
  }

  @override
  Future<List<String>> resumeItemIds(
    EmbySession session, {
    String? parentId,
    int limit = 20,
    ScanCancellation? cancellation,
  }) async {
    final value = await _request(
      session.server,
      session.kind == MediaSourceKind.jellyfin
          ? ['Items', 'Resume']
          : ['Users', session.userId, 'Items', 'Resume'],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
      query: {
        if (session.kind == MediaSourceKind.jellyfin) 'UserId': session.userId,
        'ParentId': ?parentId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Episode',
        'MediaTypes': 'Video',
        'Limit': '$limit',
        'Fields': 'SeriesId,SeriesName,IndexNumber,ParentIndexNumber,RunTimeTicks,MediaSources,UserData',
      },
    );
    final raw = value['Items'];
    if (raw is! List) return const [];
    final ids = <String>[];
    for (final entry in raw.whereType<Map>()) {
      try {
        final item = EmbyItem.fromJson(Map<String, dynamic>.from(entry));
        if (item.type == 'episode') ids.add(item.id);
      } catch (_) {
        // Ignore malformed optional resume entries.
      }
    }
    return List.unmodifiable(ids);
  }

  @override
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
        'Fields': 'People,ProviderIds,Overview,Genres,BackdropImageTags,Studios,ProductionLocations,OfficialRating,Status,MediaSources,MediaStreams,PremiereDate,EndDate,Networks,ProductionYear',
      },
      cancellation: cancellation,
    ),
    itemId,
    mediaSourceId: mediaSourceId,
  );

  @override
  Future<Uint8List?> logo(
    EmbySession session,
    String itemId, {
    int? maxWidth,
    ScanCancellation? cancellation,
  }) => _requestBytes(
    session.server,
    ['Items', itemId, 'Images', 'Logo'],
    token: session.token,
    kind: session.kind,
    cancellation: cancellation,
    maxBytes: maxArtworkBytes,
    query: {'maxWidth': '${(maxWidth ?? 900).clamp(1, 2048)}', 'quality': '90'},
  );

  @override
  Future<List<EmbyRemoteImage>> remoteImages(
    EmbySession session,
    String itemId, {
    ScanCancellation? cancellation,
  }) async {
    final value = await _request(
      session.server,
      ['Items', itemId, 'RemoteImages'],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
    );
    final raw = value['Images'];
    if (raw is! List) return const [];
    return List.unmodifiable(
      raw
          .whereType<Map>()
          .map(EmbyRemoteImage.fromServer)
          .where((image) => image.url.isNotEmpty && image.type.isNotEmpty),
    );
  }

  @override
  Future<List<EmbySeason>> seasons(
    EmbySession session,
    String seriesId, {
    ScanCancellation? cancellation,
  }) async {
    final value = await _request(
      session.server,
      ['Shows', seriesId, 'Seasons'],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
      query: {
        'UserId': session.userId,
        'Fields': 'Overview,PremiereDate,EndDate,ImageTags,BackdropImageTags,ProviderIds',
      },
    );
    final raw = value['Items'];
    if (raw is! List) return const [];
    final result = <EmbySeason>[];
    for (final item in raw.whereType<Map>()) {
      try {
        result.add(EmbySeason.fromServer(item));
      } on FormatException {
        // Ignore malformed optional metadata rather than hiding every season.
      }
    }
    return List.unmodifiable(result);
  }

  @override
  Future<List<EmbySimilarItem>> similar(
    EmbySession session,
    String itemId, {
    ScanCancellation? cancellation,
  }) async {
    final value = await _request(
      session.server,
      ['Items', itemId, 'Similar'],
      token: session.token,
      kind: session.kind,
      cancellation: cancellation,
      query: {
        'UserId': session.userId,
        'Limit': '12',
        'Fields': 'ProductionYear,CommunityRating,ImageTags,BackdropImageTags,ProviderIds',
      },
    );
    final raw = value['Items'];
    if (raw is! List) return const [];
    final result = <EmbySimilarItem>[];
    for (final item in raw.whereType<Map>()) {
      try {
        final mapped = EmbySimilarItem.fromServer(item);
        if (mapped.name.isNotEmpty &&
            (mapped.type == 'movie' || mapped.type == 'tvShow')) {
          result.add(mapped);
        }
      } on FormatException {
        // Skip malformed similar entries.
      }
    }
    return List.unmodifiable(result);
  }

  @override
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

  @override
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

  @override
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

  @override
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
                  : episodesOnly
                  ? 'OriginalTitle,Overview,ProductionYear,RunTimeTicks,ParentId,SeriesId,SeriesName,IndexNumber,ParentIndexNumber,CommunityRating,UserData,ImageTags,BackdropImageTags,MediaSources,ProviderIds,Genres,PremiereDate'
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

  @override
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
    if (_closed) {
      throw const EmbyFailure(EmbyError.network, '远程媒体客户端已关闭。');
    }
    cancellation?.check();
    HttpClientRequest? active;
    final activeBody = RemoteResponseReader();
    final cancelled = Completer<Uint8List>();
    var expired = false;
    final unlisten = cancellation?.listen(() {
      expired = true;
      active?.abort();
      unawaited(activeBody.cancel());
      httpTelemetry.recordFailure(const ScanCancelled());
      if (!cancelled.isCompleted) {
        cancelled.completeError(const ScanCancelled());
      }
    });
    final allowTransientRetry = method == 'GET';
    late Future<Uint8List> Function() sendWithRetry;

    Future<void> retryDelay(Duration duration) async {
      cancellation?.check();
      if (cancellation == null) {
        await Future<void>.delayed(duration);
        return;
      }
      final done = Completer<void>();
      final timer = Timer(duration, () {
        if (!done.isCompleted) done.complete();
      });
      final unlisten = cancellation.listen(() {
        timer.cancel();
        if (!done.isCompleted) done.completeError(const ScanCancelled());
      });
      try {
        await done.future;
      } finally {
        timer.cancel();
        unlisten();
      }
    }

    Future<Uint8List> send() async {
      final parameters = {
        ...(resource?.queryParameters ?? query),
        if (kind == MediaSourceKind.emby) 'api_key': ?token,
      };
      var uri =
          resource?.replace(queryParameters: parameters) ??
          base.replace(
            pathSegments: [
              ...base.pathSegments.where((s) => s.isNotEmpty),
              ...path,
            ],
            queryParameters: parameters,
          );
      for (var attempt = 0; attempt < 6; attempt++) {
        final trace = httpTelemetry.start(uri);
        final request = active = await _http.openUrl(method, uri);
        trace.requestReady();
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
        trace.response(response);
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
        final success = response.statusCode >= 200 && response.statusCode < 300;
        final collected = await activeBody.read(
          response,
          limit: success ? maxBytes ?? maxResponseBytes : 8192,
          tooLarge: const EmbyFailure(
            EmbyError.tooLarge,
            '服务器返回的数据超过本次安全读取上限。',
          ),
          cancellation: cancellation,
          abort: request.abort,
          truncateErrorBody: !success,
        );
        trace.bytes(collected.length);
        if (success) return collected;
        final lower = utf8
            .decode(collected, allowMalformed: true)
            .toLowerCase();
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
      throw const EmbyFailure(EmbyError.response, '服务器重定向次数过多。');
    }

    sendWithRetry = () async {
      for (var retry = 0; ; retry++) {
        try {
          return await send();
        } on ScanCancelled {
          rethrow;
        } catch (error) {
          final transientNetwork =
              error is SocketException ||
              error is HttpException ||
              error is HandshakeException ||
              error is TimeoutException;
          if (transientNetwork) httpTelemetry.recordFailure(error);
          // A provider can dispose the shared client while a reachability
          // probe is still waiting for a socket. The close is terminal for
          // that request and must not create a new backoff timer or request.
          if (_closed ||
              cancellation?.isCancelled == true ||
              !allowTransientRetry ||
              retry >= 2 ||
              !transientNetwork) {
            rethrow;
          }
          active?.abort();
          await activeBody.cancel();
          httpTelemetry.recordRetry();
          await retryDelay(Duration(milliseconds: 250 * (retry + 1)));
          cancellation?.check();
        }
      }
    };

    try {
      return await Future.any([
        sendWithRetry(),
        if (cancellation != null) cancelled.future,
      ]).timeout(
        requestTimeout ?? timeout,
        onTimeout: () {
          expired = true;
          active?.abort();
          httpTelemetry.recordFailure(TimeoutException('request timeout'));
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
      unawaited(activeBody.cancel());
      unlisten?.call();
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    PlaybackDiagnostics().recordHttpTelemetry('emby', httpTelemetry.snapshot());
    _itemPageLimits.clear();
    _http.close(force: true);
  }

  @override
  Future<RemoteDownloadProgress> download(
    EmbyPlaybackResource resource,
    File destination,
    ScanCancellation cancellation, {
    String? etag,
    void Function(RemoteDownloadProgress)? onProgress,
  }) async {
    resource.policy.requireAccess(caching: true);
    return streamRemoteDownload(
      _http,
      resource.uri,
      destination,
      cancellation,
      etag: etag,
      onProgress: onProgress,
    );
  }
}
