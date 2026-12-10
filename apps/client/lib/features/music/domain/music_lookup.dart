import '../../../domain/media_source.dart';

enum MusicLookupProvider {
  musicBrainz('MusicBrainz'),
  iTunes('iTunes'),
  lrclib('LRCLIB');

  const MusicLookupProvider(this.label);
  final String label;
}

class MusicLookupQuery {
  const MusicLookupQuery({required this.title, this.artist, this.album});

  final String title;
  final String? artist, album;
}

class MusicLookupCandidate {
  const MusicLookupCandidate({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.genre,
    this.year,
    this.trackNumber,
    this.duration,
    this.plainLyrics,
    this.syncedLyrics,
    this.artworkUri,
  });

  final String id, title;
  final String? artist, album, genre, plainLyrics, syncedLyrics;
  final int? year, trackNumber;
  final Duration? duration;
  final Uri? artworkUri;

  String? get lyrics => syncedLyrics ?? plainLyrics;
}

class MusicLookupFailure extends SourceFailure {
  const MusicLookupFailure(super.message);
}
