import '../../api/emby/emby_client.dart';
import '../../api/emby/emby_item.dart';
import '../../api/emby/emby_detail.dart';
import '../../domain/media_source.dart';
import '../../domain/remote_media_metadata.dart';
import '../../domain/remote_media_policy.dart';

/// EmbyService.mediaItem/syntheticSeriesParents; never stores authenticated URLs.
class EmbyItemMapper {
  const EmbyItemMapper(this.sourceId, this.modified);
  final String sourceId;
  final DateTime modified;
  IndexedMedia? map(EmbyItem dto, EmbyLibrary? library) {
    final type = switch (dto.type) {
      'movie' => 'movie',
      'series' => 'tvShow',
      'episode' => 'episode',
      'audio' => 'music',
      _ => null,
    };
    if (type == null) return null;
    final media = dto.mediaSource, user = dto.userData;
    final duration = dto.integer('RunTimeTicks');
    final technical = EmbyTechnicalInfo.fromSource(media, ticks: duration);
    final position = user['PlaybackPositionTicks'] as int? ?? 0;
    final percentage = (user['PlayedPercentage'] as num?)?.toDouble();
    final rating = RemoteRatingPolicy.normalizedProviderRating(
      dto.data['CommunityRating'] as num?,
    );
    final providers = dto.data['ProviderIds'];
    final tmdb = providers is Map
        ? int.tryParse(
            (providers['Tmdb'] ?? providers['TMDB'] ?? providers['tmdb'])
                .toString(),
          )
        : null;
    final parent = dto.type == 'episode'
        ? dto.text('SeriesId') ?? dto.text('ParentId')
        : null;
    return IndexedMedia(
      identity: (sourceId: sourceId, localId: dto.id),
      title: dto.name,
      type: type,
      bytes: media['Size'] as int? ?? 0,
      modified: modified,
      isSeries: dto.type == 'series',
      parentId: parent,
      year: dto.integer('ProductionYear'),
      seasonNumber: dto.integer('ParentIndexNumber'),
      episodeNumber: dto.type == 'episode' ? dto.integer('IndexNumber') : null,
      originalTitle: dto.text('OriginalTitle'),
      overview: dto.text('Overview'),
      posterPath: dto.hasPoster
          ? dto.text('PosterReference') ?? dto.id
          : type == 'music' && dto.data['AlbumPrimaryImageTag'] is String
          ? dto.text('AlbumId')
          : null,
      backdropPath: dto.hasBackdrop
          ? dto.text('BackdropReference') ?? dto.id
          : null,
      remote: RemoteMediaMetadata(
        externalId: dto.id,
        tmdbId: tmdb != null && tmdb > 0 ? tmdb : null,
        supportsQualitySelection:
            dto.data['SupportsQualitySelection'] as bool? ?? true,
        libraryId: library?.id,
        libraryName: library?.name,
        collectionType: library?.collectionType,
        durationMs: duration == null
            ? null
            : (duration ~/ 10000).clamp(0, 1 << 53),
        positionMs: (position ~/ 10000).clamp(0, 1 << 53),
        playedPercentage: percentage?.isFinite == true
            ? percentage!.clamp(0, 100)
            : null,
        watched: user['Played'] as bool? ?? false,
        favorite: user['IsFavorite'] as bool? ?? false,
        rating: rating,
        initialUserRating: (dto.data['InitialUserRating'] as num?)?.toDouble(),
        artist: (dto.data['Artists'] as List?)?.firstOrNull as String?,
        album: dto.text('Album'),
        trackNumber: type == 'music' ? dto.integer('IndexNumber') : null,
        genres: List.unmodifiable(
          (dto.data['Genres'] as List?)?.cast<String>() ?? const <String>[],
        ),
        mediaSourceId: media['Id'] as String?,
        videoCodec: technical.videoCodec,
        audioCodec: technical.audioCodec,
        resolution: technical.resolution,
        bitrate: technical.bitrate,
        container: media['Container'] as String?,
        lastPlayedAt: DateTime.tryParse(
          user['LastPlayedDate'] as String? ?? '',
        ),
      ),
    );
  }

  IndexedMedia syntheticSeries(EmbyItem episode, EmbyLibrary? library) {
    final id = episode.text('SeriesId')!;
    return IndexedMedia(
      identity: (sourceId: sourceId, localId: id),
      title: episode.text('SeriesName')!,
      type: 'tvShow',
      bytes: 0,
      modified: modified,
      isSeries: true,
      year: episode.integer('ProductionYear'),
      posterPath: id,
      remote: RemoteMediaMetadata(
        externalId: id,
        libraryId: library?.id,
        libraryName: library?.name,
        collectionType: library?.collectionType,
        genres: List.unmodifiable(
          (episode.data['Genres'] as List?)?.cast<String>() ?? const <String>[],
        ),
        rating: RemoteRatingPolicy.normalizedProviderRating(
          episode.data['CommunityRating'] as num?,
        ),
      ),
    );
  }
}
