import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../../domain/media_source.dart';

enum MusicLibrarySection {
  songs('歌曲'),
  albums('专辑'),
  artists('艺术家'),
  recent('最近播放');

  const MusicLibrarySection(this.label);
  final String label;
}

class MusicTrack {
  const MusicTrack({
    required this.identity,
    required this.title,
    this.artist,
    this.album,
    this.genre,
    this.trackNumber,
    this.year,
    this.duration,
    this.lastPlayedAt,
    this.listeningPosition = Duration.zero,
    this.playCount = 0,
    this.artworkPath,
    this.remoteArtworkId,
    this.artworkRevision = 0,
    this.hasEmbeddedArtwork = false,
    this.metadataProvider,
    this.remote = false,
    this.networkFile = false,
    this.favorite = false,
    this.addedAt,
  });

  final MediaIdentity identity;
  final String title;
  final String? artist, album, genre;
  final int? trackNumber, year;
  final Duration? duration;
  final DateTime? lastPlayedAt;
  final Duration listeningPosition;
  final int playCount;
  final String? artworkPath, remoteArtworkId;
  final int artworkRevision;
  final bool hasEmbeddedArtwork;
  final String? metadataProvider;
  final bool remote;
  final bool networkFile;
  final bool favorite;
  final DateTime? addedAt;

  String get displayArtist => _display(artist, '未知艺术家');
  String get displayAlbum => _display(album, '未知专辑');
  double get listeningProgress {
    final total = duration?.inMilliseconds ?? 0;
    return total > 0
        ? (listeningPosition.inMilliseconds / total).clamp(0.0, 1.0)
        : 0;
  }

  static String _display(String? value, String fallback) =>
      value == null || value.trim().isEmpty ? fallback : value.trim();
}

class MusicGroup {
  MusicGroup({
    required this.title,
    required this.subtitle,
    required Iterable<MusicTrack> tracks,
  }) : tracks = List.unmodifiable(tracks);

  final String title, subtitle;
  final List<MusicTrack> tracks;
}

final _marks = RegExp(r'\p{M}', unicode: true);
String _musicKey(String name) =>
    unorm.nfkd(name).replaceAll(_marks, '').toLowerCase();

class MusicLibrarySnapshot {
  MusicLibrarySnapshot(Iterable<MusicTrack> entries) {
    final titleKeys = {
      for (final entry in entries) entry: _musicKey(entry.title),
    };
    final albumKeys = {
      for (final entry in titleKeys.keys) entry: _musicKey(entry.displayAlbum),
    };
    int byTitle(MusicTrack a, MusicTrack b) {
      final order = titleKeys[a]!.compareTo(titleKeys[b]!);
      if (order != 0) return order;
      final source = a.identity.sourceId.compareTo(b.identity.sourceId);
      return source != 0
          ? source
          : a.identity.localId.compareTo(b.identity.localId);
    }

    int byAlbumTrack(MusicTrack a, MusicTrack b) {
      final album = albumKeys[a]!.compareTo(albumKeys[b]!);
      if (album != 0) return album;
      final number = (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
      return number != 0 ? number : byTitle(a, b);
    }

    tracks = List.unmodifiable(titleKeys.keys.toList()..sort(byTitle));
    final albumTracks = <(String, String), List<MusicTrack>>{};
    final artistTracks = <String, List<MusicTrack>>{};
    for (final track in tracks) {
      final artist = _musicKey(track.displayArtist);
      (albumTracks[(albumKeys[track]!, artist)] ??= []).add(track);
      (artistTracks[artist] ??= []).add(track);
    }
    albums = List.unmodifiable([
      for (final key in (albumTracks.keys.toList()..sort(_compareAlbumKeys)))
        MusicGroup(
          title: albumTracks[key]!.first.displayAlbum,
          subtitle: albumTracks[key]!.first.displayArtist,
          tracks: albumTracks[key]!..sort(byAlbumTrack),
        ),
    ]);
    artists = List.unmodifiable([
      for (final key in (artistTracks.keys.toList()..sort()))
        MusicGroup(
          title: artistTracks[key]!.first.displayArtist,
          subtitle: '${artistTracks[key]!.length} 首歌曲',
          tracks: artistTracks[key]!..sort(byAlbumTrack),
        ),
    ]);
    recent = List.unmodifiable(
      [
        for (final track in tracks)
          if (track.lastPlayedAt != null) track,
      ]..sort((a, b) {
        final time = b.lastPlayedAt!.compareTo(a.lastPlayedAt!);
        return time != 0 ? time : byTitle(a, b);
      }),
    );
  }

  late final List<MusicTrack> tracks;
  late final List<MusicGroup> albums, artists;
  late final List<MusicTrack> recent;

  static int _compareAlbumKeys((String, String) a, (String, String) b) {
    final title = a.$1.compareTo(b.$1);
    return title != 0 ? title : a.$2.compareTo(b.$2);
  }
}
