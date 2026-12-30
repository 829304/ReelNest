/// Token-free server metadata. Resource URLs are prepared with a live session.
class RemoteMediaMetadata {
  const RemoteMediaMetadata({
    required this.externalId,
    this.libraryId,
    this.libraryName,
    this.collectionType,
    this.durationMs,
    this.positionMs = 0,
    this.playedPercentage,
    this.watched = false,
    this.favorite = false,
    this.rating,
    this.initialUserRating,
    this.artist,
    this.album,
    this.trackNumber,
    this.genres = const [],
    this.mediaSourceId,
    this.container,
    this.lastPlayedAt,
    this.videoCodec,
    this.audioCodec,
    this.resolution,
    this.bitrate,
    this.supportsQualitySelection = true,
    this.tmdbId,
  });
  final String externalId;
  final int? tmdbId;
  final String? libraryId,
      libraryName,
      collectionType,
      artist,
      album,
      mediaSourceId,
      container;
  final int? durationMs, trackNumber;
  final int positionMs;

  /// Emby series often report a percentage without a runtime or position.
  final double? playedPercentage;
  final bool watched, favorite;
  final double? rating;

  /// Imported personal stars (0–5), only used when local preferences are absent.
  final double? initialUserRating;
  final List<String> genres;
  final DateTime? lastPlayedAt;
  final String? videoCodec, audioCodec, resolution;
  final int? bitrate;
  final bool supportsQualitySelection;

  /// Overrides only the selected media version while keeping the same item
  /// identity, progress and server metadata.
  RemoteMediaMetadata withMediaSource({
    String? mediaSourceId,
    String? container,
    String? resolution,
    String? videoCodec,
    String? audioCodec,
    int? bitrate,
  }) => RemoteMediaMetadata(
    externalId: externalId,
    libraryId: libraryId,
    libraryName: libraryName,
    collectionType: collectionType,
    durationMs: durationMs,
    positionMs: positionMs,
    playedPercentage: playedPercentage,
    watched: watched,
    favorite: favorite,
    rating: rating,
    initialUserRating: initialUserRating,
    artist: artist,
    album: album,
    trackNumber: trackNumber,
    genres: genres,
    mediaSourceId: mediaSourceId ?? this.mediaSourceId,
    container: container ?? this.container,
    lastPlayedAt: lastPlayedAt,
    videoCodec: videoCodec ?? this.videoCodec,
    audioCodec: audioCodec ?? this.audioCodec,
    resolution: resolution ?? this.resolution,
    bitrate: bitrate ?? this.bitrate,
    supportsQualitySelection: supportsQualitySelection,
    tmdbId: tmdbId,
  );

  Map<String, dynamic> toJson() => {
    'externalId': externalId,
    if (tmdbId != null) 'tmdbId': tmdbId,
    'libraryId': libraryId,
    'libraryName': libraryName,
    'collectionType': collectionType,
    'durationMs': durationMs,
    'positionMs': positionMs,
    'playedPercentage': playedPercentage,
    'watched': watched,
    'favorite': favorite,
    'rating': rating,
    'initialUserRating': initialUserRating,
    'artist': artist,
    'album': album,
    if (trackNumber != null) 'trackNumber': trackNumber,
    'genres': genres,
    'mediaSourceId': mediaSourceId,
    'container': container,
    'lastPlayedAt': lastPlayedAt?.toIso8601String(),
    'videoCodec': videoCodec,
    'audioCodec': audioCodec,
    'resolution': resolution,
    'bitrate': bitrate,
    'supportsQualitySelection': supportsQualitySelection,
  };
  factory RemoteMediaMetadata.fromJson(Map<String, dynamic> json) =>
      RemoteMediaMetadata(
        externalId: json['externalId'] as String,
        tmdbId: json['tmdbId'] as int?,
        libraryId: json['libraryId'] as String?,
        libraryName: json['libraryName'] as String?,
        collectionType: json['collectionType'] as String?,
        durationMs: json['durationMs'] as int?,
        positionMs: json['positionMs'] as int? ?? 0,
        playedPercentage: (json['playedPercentage'] as num?)?.toDouble(),
        watched: json['watched'] as bool? ?? false,
        favorite: json['favorite'] as bool? ?? false,
        rating: (json['rating'] as num?)?.toDouble(),
        initialUserRating: (json['initialUserRating'] as num?)?.toDouble(),
        artist: json['artist'] as String?,
        album: json['album'] as String?,
        trackNumber: json['trackNumber'] as int?,
        genres: (json['genres'] as List?)?.cast<String>() ?? const [],
        mediaSourceId: json['mediaSourceId'] as String?,
        container: json['container'] as String?,
        lastPlayedAt: DateTime.tryParse(json['lastPlayedAt'] as String? ?? ''),
        videoCodec: json['videoCodec'] as String?,
        audioCodec: json['audioCodec'] as String?,
        resolution: json['resolution'] as String?,
        bitrate: json['bitrate'] as int?,
        supportsQualitySelection:
            json['supportsQualitySelection'] as bool? ?? true,
      );
}
