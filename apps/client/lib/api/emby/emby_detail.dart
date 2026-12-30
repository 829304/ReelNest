import '../../domain/media_source.dart';

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;
List<String> _texts(Object? value, {int? limit}) {
  final values = (value is List ? value : const [])
      .map(_text)
      .whereType<String>();
  return List.unmodifiable(limit == null ? values : values.take(limit));
}

int? _positive(Object? value) => value is int && value > 0 ? value : null;

int? _asInt(Object? value) => value is int
    ? value
    : value is num
    ? value.toInt()
    : int.tryParse(value?.toString() ?? '');
double? _asDouble(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
bool _asBool(Object? value) =>
    value == true || value?.toString().toLowerCase() == 'true';

String? _safeFileName(Object? value) {
  final text = _text(value);
  if (text == null || text.contains('://')) return null;
  final name = text.split(RegExp(r'[/\\]')).last.trim();
  if (name.isEmpty || name.length > 200) return null;
  return name;
}

/// Display-only media stream metadata. Authentication URLs and raw server DTO
/// fields never enter this model or its cache representation.
class EmbyMediaStream {
  const EmbyMediaStream({
    required this.type,
    this.index,
    this.title,
    this.displayTitle,
    this.language,
    this.codec,
    this.profile,
    this.pixelFormat,
    this.videoRange,
    this.channelLayout,
    this.aspectRatio,
    this.level,
    this.width,
    this.height,
    this.channels,
    this.sampleRate,
    this.bitrate,
    this.bitDepth,
    this.refFrames,
    this.frameRate,
    this.isDefault = false,
    this.isForced = false,
    this.isExternal = false,
  });

  final String type;
  final int? index;
  final String? title, displayTitle, language, codec, profile;
  final String? pixelFormat, videoRange, channelLayout, aspectRatio;
  final int? level, width, height, channels, sampleRate, bitrate;
  final int? bitDepth, refFrames;
  final double? frameRate;
  final bool isDefault, isForced, isExternal;

  Map<String, dynamic> toJson() => {
    'type': type,
    'index': index,
    'title': title,
    'displayTitle': displayTitle,
    'language': language,
    'codec': codec,
    'profile': profile,
    'pixelFormat': pixelFormat,
    'videoRange': videoRange,
    'channelLayout': channelLayout,
    'aspectRatio': aspectRatio,
    'level': level,
    'width': width,
    'height': height,
    'channels': channels,
    'sampleRate': sampleRate,
    'bitrate': bitrate,
    'bitDepth': bitDepth,
    'refFrames': refFrames,
    'frameRate': frameRate,
    'isDefault': isDefault,
    'isForced': isForced,
    'isExternal': isExternal,
  };

  factory EmbyMediaStream.fromJson(Map<String, dynamic> json) =>
      EmbyMediaStream(
        type: json['type'] as String,
        index: json['index'] as int?,
        title: json['title'] as String?,
        displayTitle: json['displayTitle'] as String?,
        language: json['language'] as String?,
        codec: json['codec'] as String?,
        profile: json['profile'] as String?,
        pixelFormat: json['pixelFormat'] as String?,
        videoRange: json['videoRange'] as String?,
        channelLayout: json['channelLayout'] as String?,
        aspectRatio: json['aspectRatio'] as String?,
        level: json['level'] as int?,
        width: json['width'] as int?,
        height: json['height'] as int?,
        channels: json['channels'] as int?,
        sampleRate: json['sampleRate'] as int?,
        bitrate: json['bitrate'] as int?,
        bitDepth: json['bitDepth'] as int?,
        refFrames: json['refFrames'] as int?,
        frameRate: (json['frameRate'] as num?)?.toDouble(),
        isDefault: json['isDefault'] as bool? ?? false,
        isForced: json['isForced'] as bool? ?? false,
        isExternal: json['isExternal'] as bool? ?? false,
      );

  factory EmbyMediaStream.fromServer(Map raw) {
    final type = _text(raw['Type'])?.toLowerCase() ?? '';
    return EmbyMediaStream(
      type: type,
      index: _asInt(raw['Index']),
      title: _text(raw['Title']),
      displayTitle: _text(raw['DisplayTitle']),
      language: _text(raw['Language']),
      codec: _text(raw['Codec']),
      profile: _text(raw['Profile']),
      pixelFormat: _text(raw['PixelFormat']),
      videoRange: _text(raw['VideoRange']),
      channelLayout: _text(raw['ChannelLayout']),
      aspectRatio: _text(raw['AspectRatio']),
      level: _positive(_asInt(raw['Level'])),
      width: _positive(_asInt(raw['Width'])),
      height: _positive(_asInt(raw['Height'])),
      channels: _positive(_asInt(raw['Channels'])),
      sampleRate: _positive(_asInt(raw['SampleRate'])),
      bitrate: _positive(_asInt(raw['BitRate']) ?? _asInt(raw['Bitrate'])),
      bitDepth: _positive(_asInt(raw['BitDepth'])),
      refFrames: _positive(_asInt(raw['RefFrames'])),
      frameRate: _positiveDouble(
        _asDouble(raw['RealFrameRate']) ?? _asDouble(raw['AverageFrameRate']),
      ),
      isDefault: _asBool(raw['IsDefault']),
      isForced: _asBool(raw['IsForced']),
      isExternal: _asBool(raw['IsExternal']),
    );
  }
}

double? _positiveDouble(Object? value) =>
    value is double && value > 0 ? value : null;

/// Server-provided external platform rating (for example IMDb or Rotten
/// Tomatoes). Only display values are kept; unknown sources are ignored by UI.
class EmbyRating {
  const EmbyRating({
    required this.source,
    required this.value,
    this.percent = false,
  });

  final String source;
  final double value;
  final bool percent;

  Map<String, dynamic> toJson() => {
    'source': source,
    'value': value,
    'percent': percent,
  };

  factory EmbyRating.fromJson(Map<String, dynamic> json) => EmbyRating(
    source: json['source'] as String,
    value: (json['value'] as num).toDouble(),
    percent: json['percent'] as bool? ?? false,
  );

  /// Accepts both the generic `Ratings` list shape and Plex-derived entries.
  factory EmbyRating.fromServer(Map raw) {
    final source =
        (_text(raw['Source']) ?? _text(raw['Name']) ?? _text(raw['Type']) ?? '')
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final value = _asDouble(raw['Value'] ?? raw['Rating']);
    final percent =
        _asBool(raw['Percent']) ||
        _asBool(raw['IsPercentage']) ||
        source.contains('tomato') ||
        (value != null && value > 10);
    return EmbyRating(source: source, value: value ?? 0, percent: percent);
  }
}

/// Only display fields and image identities survive parsing. Never store the
/// raw server DTO: MediaSources/People can contain authenticated resource URLs.
class EmbyPerson {
  const EmbyPerson({
    required this.key,
    required this.name,
    required this.role,
    required this.category,
    this.imageId,
    this.department,
  });
  final String key, name, role, category;
  final String? imageId, department;
  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'role': role,
    'category': category,
    'imageId': imageId,
    'department': department,
  };
  factory EmbyPerson.fromJson(Map<String, dynamic> json) => EmbyPerson(
    key: json['key'] as String,
    name: json['name'] as String,
    role: json['role'] as String,
    category: json['category'] as String,
    imageId: json['imageId'] as String?,
    department: json['department'] as String?,
  );
}

class EmbyTechnicalInfo {
  const EmbyTechnicalInfo({
    this.videoCodec,
    this.audioCodec,
    this.width,
    this.height,
    this.bitrate,
    this.size,
    this.container,
    this.durationMs,
  });
  final String? videoCodec, audioCodec, container;
  final int? width, height, bitrate, size, durationMs;
  String? get resolution =>
      width != null && height != null ? '${width}x$height' : null;
  factory EmbyTechnicalInfo.fromSource(Map source, {int? ticks}) {
    final rawStreams = source['MediaStreams'];
    final streams = (rawStreams is List ? rawStreams : const [])
        .whereType<Map>();
    final video =
        streams
            .where((s) => s['Type']?.toString().toLowerCase() == 'video')
            .firstOrNull ??
        const {};
    final audio =
        streams
            .where((s) => s['Type']?.toString().toLowerCase() == 'audio')
            .firstOrNull ??
        const {};
    return EmbyTechnicalInfo(
      videoCodec: _text(video['Codec']),
      audioCodec: _text(audio['Codec']),
      width: _positive(video['Width']),
      height: _positive(video['Height']),
      bitrate:
          _positive(source['Bitrate']) ??
          _positive(video['BitRate']) ??
          _positive(video['Bitrate']),
      size: _positive(source['Size']),
      container: _text(source['Container']),
      durationMs: ticks == null ? null : (ticks ~/ 10000).clamp(0, 1 << 53),
    );
  }
  Map<String, dynamic> toJson() => {
    'videoCodec': videoCodec,
    'audioCodec': audioCodec,
    'width': width,
    'height': height,
    'bitrate': bitrate,
    'size': size,
    'container': container,
    'durationMs': durationMs,
  };
  factory EmbyTechnicalInfo.fromJson(Map<String, dynamic> json) =>
      EmbyTechnicalInfo(
        videoCodec: json['videoCodec'] as String?,
        audioCodec: json['audioCodec'] as String?,
        width: json['width'] as int?,
        height: json['height'] as int?,
        bitrate: json['bitrate'] as int?,
        size: json['size'] as int?,
        container: json['container'] as String?,
        durationMs: json['durationMs'] as int?,
      );
}

/// Remote image candidate advertised by the Emby server for an item that has
/// no locally stored artwork. Only display metadata and a validated HTTPS URL
/// are kept; no provider credential or authenticated URL is stored.
class EmbyRemoteImage {
  const EmbyRemoteImage({
    required this.type,
    required this.url,
    this.provider,
    this.width,
    this.height,
    this.communityRating,
    this.voteCount,
    this.language,
  });

  final String type, url;
  final String? provider, language;
  final int? width, height;
  final double? communityRating;
  final int? voteCount;

  factory EmbyRemoteImage.fromServer(Map raw) {
    final url = _text(raw['Url']) ?? '';
    final uri = Uri.tryParse(url);
    final safeUrl =
        uri != null &&
            uri.scheme == 'https' &&
            uri.userInfo.isEmpty &&
            uri.host.isNotEmpty
        ? uri.toString()
        : '';
    return EmbyRemoteImage(
      type: _text(raw['Type']) ?? '',
      url: safeUrl,
      provider: _text(raw['ProviderName']),
      width: _positive(_asInt(raw['Width'])),
      height: _positive(_asInt(raw['Height'])),
      communityRating: _asDouble(raw['CommunityRating']),
      voteCount: _positive(_asInt(raw['VoteCount'])),
      language: _text(raw['Language']),
    );
  }
}

/// One selectable media version/part returned in `MediaSources`. Only safe
/// display labels and technical summary fields are retained for caching.
class EmbyMediaSource {
  const EmbyMediaSource({
    required this.id,
    this.name,
    this.container,
    this.size,
    this.bitrate,
    this.width,
    this.height,
    this.videoCodec,
    this.audioCodec,
  });

  final String id;
  final String? name, container, videoCodec, audioCodec;
  final int? size, bitrate, width, height;

  static EmbyMediaSource? fromServer(Map raw) {
    final id = _text(raw['Id']);
    if (id == null) return null;
    EmbyMediaStream? video;
    EmbyMediaStream? audio;
    for (final entry in (raw['MediaStreams'] as List? ?? []).whereType<Map>()) {
      final stream = EmbyMediaStream.fromServer(entry);
      if (stream.type == 'video') {
        video ??= stream;
      } else if (stream.type == 'audio') {
        audio ??= stream;
      }
    }
    final rawContainer = _text(raw['Container'])?.toLowerCase();
    final container =
        rawContainer != null && RegExp(r'^[a-z0-9]+$').hasMatch(rawContainer)
        ? rawContainer
        : null;
    return EmbyMediaSource(
      id: id,
      name: _safeFileName(raw['Name'] ?? raw['File']),
      container: container,
      size: _positive(_asInt(raw['Size'])),
      bitrate: _positive(_asInt(raw['Bitrate']) ?? _asInt(raw['BitRate'])),
      width: video?.width,
      height: video?.height,
      videoCodec: _text(video?.codec),
      audioCodec: _text(audio?.codec),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'container': container,
    'size': size,
    'bitrate': bitrate,
    'width': width,
    'height': height,
    'videoCodec': videoCodec,
    'audioCodec': audioCodec,
  };

  factory EmbyMediaSource.fromJson(Map<String, dynamic> json) =>
      EmbyMediaSource(
        id: json['id'] as String,
        name: json['name'] as String?,
        container: json['container'] as String?,
        size: json['size'] as int?,
        bitrate: json['bitrate'] as int?,
        width: json['width'] as int?,
        height: json['height'] as int?,
        videoCodec: json['videoCodec'] as String?,
        audioCodec: json['audioCodec'] as String?,
      );
}

class EmbyDetail {
  const EmbyDetail({
    required this.itemId,
    required this.people,
    required this.backdropCount,
    required this.hasPoster,
    this.hasLogo = false,
    required this.technical,
    this.versions = const {},
    this.overview,
    this.status,
    this.contentRating,
    this.tmdbId,
    this.imdbId,
    this.tmdbKind = 'movie',
    this.countries = const [],
    this.companies = const [],
    this.genres = const [],
    this.networks = const [],
    this.firstAirDate,
    this.endDate,
    this.originalLanguage,
    this.streams = const [],
    this.mediaFileName,
    this.ratings = const [],
    this.mediaSources = const [],
  });
  final String itemId, tmdbKind;
  final String? overview, status, contentRating, tmdbId, imdbId;
  final List<EmbyPerson> people;
  final List<String> countries, companies, genres;
  final List<String> networks;
  final String? firstAirDate, endDate, originalLanguage;
  final int backdropCount;
  final bool hasPoster;
  final bool hasLogo;
  final EmbyTechnicalInfo technical;
  final Map<String, EmbyTechnicalInfo> versions;
  final List<EmbyMediaStream> streams;
  final String? mediaFileName;
  final List<EmbyRating> ratings;
  final List<EmbyMediaSource> mediaSources;
  List<EmbyPerson> get cast =>
      people.where((p) => p.category == 'cast').toList(growable: false);
  List<EmbyPerson> get crew =>
      people.where((p) => p.category == 'crew').toList(growable: false);

  factory EmbyDetail.fromServer(
    Map<String, dynamic> dto,
    String expectedId, {
    String? mediaSourceId,
  }) {
    if (dto['Id'] != expectedId) throw const SourceFailure('远程媒体库详情条目标识不匹配。');
    for (final field in [
      'People',
      'BackdropImageTags',
      'Studios',
      'ProductionLocations',
      'Genres',
      'Networks',
      'MediaSources',
    ]) {
      if (dto[field] != null && dto[field] is! List) {
        throw const SourceFailure('远程媒体库详情响应无效。');
      }
    }
    for (final field in ['ImageTags', 'ProviderIds']) {
      if (dto[field] != null && dto[field] is! Map) {
        throw const SourceFailure('远程媒体库详情响应无效。');
      }
    }
    final people = <EmbyPerson>[];
    final seen = <String>{};
    for (final raw
        in (dto['People'] as List? ?? []).take(28).whereType<Map>()) {
      final name = _text(raw['Name']);
      if (name == null) continue;
      final type = _text(raw['Type']) ?? _text(raw['type']);
      final category =
          ['actor', 'gueststar'].contains((type ?? 'Actor').toLowerCase())
          ? 'cast'
          : 'crew';
      final role =
          _text(raw['Role']) ??
          switch (type) {
            'Actor' || 'Composer' || 'GuestStar' || null => '演员',
            'Director' => '导演',
            'Writer' => '编剧',
            'Producer' => '制片',
            _ => type,
          };
      final personId = _text(raw['Id']);
      final key = personId ?? 'name:$name';
      if (!seen.add('$key|$category|$role')) continue;
      people.add(
        EmbyPerson(
          key: key,
          name: name,
          role: role,
          category: category,
          department: type,
          imageId: raw['PrimaryImageTag'] != null
              ? _text(raw['ImageReference']) ?? personId
              : null,
        ),
      );
    }
    final sources = (dto['MediaSources'] as List? ?? [])
        .whereType<Map>()
        .toList(growable: false);
    final mediaSources = <EmbyMediaSource>[];
    final sourceIds = <String>{};
    for (final raw in sources) {
      final parsed = EmbyMediaSource.fromServer(raw);
      if (parsed != null && sourceIds.add(parsed.id)) mediaSources.add(parsed);
    }
    final source =
        sources.where((s) => s['Id'] == mediaSourceId).firstOrNull ??
        sources.firstOrNull ??
        const {};
    // Only opaque resource IDs and display metadata may cross the cache boundary.
    final versions = <String, EmbyTechnicalInfo>{};
    for (final candidate in sources) {
      final id = _text(candidate['Id']);
      if (candidate['IsMultipart'] == true ||
          id == null ||
          !RegExp(r'^[a-zA-Z0-9_.:-]{1,256}$').hasMatch(id) ||
          versions.containsKey(id)) {
        continue;
      }
      versions[id] = EmbyTechnicalInfo.fromSource(
        candidate,
        ticks:
            _positive(candidate['RunTimeTicks']) ??
            _positive(dto['RunTimeTicks']),
      );
    }
    final streams = <EmbyMediaStream>[];
    for (final raw
        in (source['MediaStreams'] as List? ?? []).whereType<Map>()) {
      final stream = EmbyMediaStream.fromServer(raw);
      if (const {'video', 'audio', 'subtitle'}.contains(stream.type)) {
        streams.add(stream);
      }
    }
    final ratings = <EmbyRating>[];
    for (final raw in (dto['Ratings'] as List? ?? []).whereType<Map>()) {
      final rating = EmbyRating.fromServer(raw);
      if (rating.value > 0 && rating.source.isNotEmpty) {
        ratings.add(rating);
      }
    }
    final providers = dto['ProviderIds'] as Map? ?? const {};
    final tmdb = _text(providers['Tmdb']) ?? _text(providers['TmdbId']);
    final imdb = _text(providers['Imdb']) ?? _text(providers['IMDB']);
    return EmbyDetail(
      itemId: expectedId,
      versions: Map.unmodifiable(versions),
      people: List.unmodifiable(people),
      backdropCount: (dto['BackdropImageTags'] as List? ?? []).length,
      hasPoster: (dto['ImageTags'] as Map?)?['Primary'] != null,
      hasLogo: (dto['ImageTags'] as Map?)?['Logo'] != null,
      technical: EmbyTechnicalInfo.fromSource(
        source,
        ticks: dto['RunTimeTicks'] as int?,
      ),
      streams: List.unmodifiable(streams),
      mediaFileName: _safeFileName(source['Name']),
      mediaSources: List.unmodifiable(mediaSources),
      ratings: List.unmodifiable(ratings),
      overview: _text(dto['Overview']),
      status: _text(dto['Status']),
      contentRating: _text(dto['OfficialRating']),
      countries: _texts(dto['ProductionLocations'], limit: 8),
      companies: List.unmodifiable(
        (dto['Studios'] as List? ?? [])
            .whereType<Map>()
            .map((s) => _text(s['Name']))
            .whereType<String>()
            .take(8),
      ),
      genres: _texts(dto['Genres']),
      networks: List.unmodifiable(
        (dto['Networks'] as List? ?? [])
            .map((value) => value is Map ? _text(value['Name']) : _text(value))
            .whereType<String>(),
      ),
      firstAirDate: _text(dto['PremiereDate']),
      endDate: _text(dto['EndDate']),
      originalLanguage: _text(dto['OriginalLanguage']),
      tmdbId: tmdb != null && RegExp(r'^\d+$').hasMatch(tmdb) ? tmdb : null,
      imdbId: imdb != null && RegExp(r'^tt\d+$').hasMatch(imdb) ? imdb : null,
      tmdbKind: dto['Type']?.toString().toLowerCase() == 'movie'
          ? 'movie'
          : 'tv',
    );
  }

  Map<String, dynamic> toJson() => {
    'itemId': itemId,
    'people': people.map((p) => p.toJson()).toList(),
    'backdropCount': backdropCount,
    'hasPoster': hasPoster,
    'hasLogo': hasLogo,
    'technical': technical.toJson(),
    'streams': streams.map((stream) => stream.toJson()).toList(),
    'mediaFileName': mediaFileName,
    'mediaSources': mediaSources.map((source) => source.toJson()).toList(),
    'ratings': ratings.map((rating) => rating.toJson()).toList(),
    if (versions.length > 1)
      'versions': versions.map((id, v) => MapEntry(id, v.toJson())),
    'overview': overview,
    'status': status,
    'contentRating': contentRating,
    'tmdbId': tmdbId,
    'imdbId': imdbId,
    'tmdbKind': tmdbKind,
    'countries': countries,
    'companies': companies,
    'genres': genres,
    'networks': networks,
    'firstAirDate': firstAirDate,
    'endDate': endDate,
    'originalLanguage': originalLanguage,
  };
  factory EmbyDetail.fromJson(Map<String, dynamic> json) => EmbyDetail(
    itemId: json['itemId'] as String,
    people: List.unmodifiable(
      (json['people'] as List).map(
        (p) => EmbyPerson.fromJson(p as Map<String, dynamic>),
      ),
    ),
    backdropCount: json['backdropCount'] as int,
    hasPoster: json['hasPoster'] as bool,
    hasLogo: json['hasLogo'] as bool? ?? false,
    versions:
        (json['versions'] as Map<String, dynamic>? ?? const <String, dynamic>{})
            .map(
              (key, v) => MapEntry(
                key,
                EmbyTechnicalInfo.fromJson(v as Map<String, dynamic>),
              ),
            ),
    technical: EmbyTechnicalInfo.fromJson(
      json['technical'] as Map<String, dynamic>,
    ),
    streams: List.unmodifiable(
      ((json['streams'] as List?) ?? const []).whereType<Map>().map(
        (s) => EmbyMediaStream.fromJson(Map<String, dynamic>.from(s)),
      ),
    ),
    mediaFileName: json['mediaFileName'] as String?,
    mediaSources: List.unmodifiable(
      ((json['mediaSources'] as List?) ?? const []).whereType<Map>().map(
        (source) => EmbyMediaSource.fromJson(Map<String, dynamic>.from(source)),
      ),
    ),
    ratings: List.unmodifiable(
      ((json['ratings'] as List?) ?? const []).whereType<Map>().map(
        (r) => EmbyRating.fromJson(Map<String, dynamic>.from(r)),
      ),
    ),
    overview: json['overview'] as String?,
    status: json['status'] as String?,
    contentRating: json['contentRating'] as String?,
    tmdbId: json['tmdbId'] as String?,
    imdbId: json['imdbId'] as String?,
    tmdbKind: json['tmdbKind'] as String,
    countries: (json['countries'] as List).cast<String>(),
    companies: (json['companies'] as List).cast<String>(),
    genres: (json['genres'] as List).cast<String>(),
    networks: _texts(json['networks']),
    firstAirDate: json['firstAirDate'] as String?,
    endDate: json['endDate'] as String?,
    originalLanguage: json['originalLanguage'] as String?,
  );
}
