import 'dart:typed_data';

import '../../../domain/media_source.dart';
import '../domain/music_library.dart';
import '../domain/music_lookup.dart';
import 'music_lookup_client.dart';

class MusicBatchMatch {
  const MusicBatchMatch({
    required this.candidate,
    this.lyrics,
    this.artwork,
    this.warnings = const [],
  });

  final MusicLookupCandidate candidate;
  final String? lyrics;
  final Uint8List? artwork;
  final List<String> warnings;
}

/// Prepares candidates for review. The caller decides what to persist or write.
class MusicBatchLookup {
  const MusicBatchLookup(this.client);

  final MusicLookupClient client;

  Future<MusicBatchMatch?> match(
    MusicTrack track, {
    required MusicLookupProvider provider,
    required bool includeLyrics,
    bool includeArtwork = true,
    bool? preserveArtwork,
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    if (track.remote || provider == MusicLookupProvider.lrclib) {
      return null;
    }
    final candidate = (await client.search(
      provider,
      MusicLookupQuery(
        title: track.title,
        artist: track.artist,
        album: track.album,
      ),
      cancellation: cancellation,
    )).firstOrNull;
    cancellation?.check();
    if (candidate == null) return null;

    final warnings = <String>[];
    final keepArtwork =
        preserveArtwork ?? (track.artworkPath?.trim().isNotEmpty ?? false);
    Uint8List? artwork;
    if (includeArtwork && !keepArtwork) {
      try {
        artwork = await fetchArtwork(candidate, cancellation: cancellation);
      } on MusicLookupFailure catch (error) {
        warnings.add(error.message);
      }
    }

    String? lyrics;
    if (includeLyrics) {
      try {
        lyrics = (await client.search(
          MusicLookupProvider.lrclib,
          MusicLookupQuery(
            title: candidate.title,
            artist: candidate.artist ?? track.artist,
            album: candidate.album ?? track.album,
          ),
          cancellation: cancellation,
        )).firstOrNull?.lyrics;
      } on MusicLookupFailure catch (error) {
        warnings.add(error.message);
      }
    }
    cancellation?.check();
    return MusicBatchMatch(
      candidate: candidate,
      lyrics: lyrics,
      artwork: artwork,
      warnings: List.unmodifiable(warnings),
    );
  }

  Future<Uint8List?> fetchArtwork(
    MusicLookupCandidate candidate, {
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    final uri = candidate.artworkUri;
    final source = client;
    return uri != null && source is MusicLookupArtworkClient
        ? (source as MusicLookupArtworkClient).fetchArtwork(
            uri,
            cancellation: cancellation,
          )
        : null;
  }
}
