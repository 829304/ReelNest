import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../data/music_batch_lookup.dart';
import '../data/music_repository.dart';
import '../data/music_tag_writer.dart';
import '../domain/music_library.dart';
import '../domain/music_lookup.dart';
import '../domain/music_tag_apply_result.dart';
import 'music_lookup_provider.dart';
import 'music_providers.dart';

export '../domain/music_tag_apply_result.dart';

enum MusicBatchScope { unmatched, all, missingArtwork, favorites }

class MusicBatchDraft {
  const MusicBatchDraft({
    required this.tags,
    this.artworkPath,
    this.artworkReference,
    this.warnings = const [],
  });

  final Map<String, Object?> tags;
  final String? artworkPath, artworkReference;
  final List<String> warnings;
}

final musicBatchTagsProvider = Provider<MusicBatchTags>((ref) {
  return MusicBatchTags(
    ref.watch(musicRepositoryProvider),
    MusicBatchLookup(ref.watch(musicLookupClientProvider)),
  );
});

class MusicBatchTags {
  MusicBatchTags(this._repository, this._lookup);

  final MusicRepository _repository;
  final MusicBatchLookup _lookup;

  static bool supportsFileTags(MusicTrack track) =>
      !track.remote && MusicTagWriter.supportsFormat(track.identity.localId);

  Future<List<MusicTrack>> tracks(MusicBatchScope scope) async {
    final library = await _repository.load();
    return library.tracks
        .where((track) {
          return switch (scope) {
            MusicBatchScope.unmatched =>
              track.artist?.trim().isNotEmpty != true ||
                  track.album?.trim().isNotEmpty != true ||
                  track.metadataProvider == null,
            MusicBatchScope.all => true,
            MusicBatchScope.missingArtwork => track.artworkPath == null,
            MusicBatchScope.favorites => track.favorite,
          };
        })
        .toList(growable: false);
  }

  Future<MusicBatchDraft?> match(
    MusicTrack track, {
    required MusicLookupProvider provider,
    required bool includeLyrics,
    required ScanCancellation cancellation,
  }) async {
    if (track.remote) throw const SourceFailure('远程曲目由服务器管理。');
    final match = await _lookup.match(
      track,
      provider: provider,
      includeLyrics: includeLyrics,
      preserveArtwork: track.hasEmbeddedArtwork,
      cancellation: cancellation,
    );
    cancellation.check();
    if (match == null) return null;
    final candidate = match.candidate;
    final warnings = [...match.warnings];
    ({String reference, String path})? artwork;
    if (match.artwork case final bytes?) {
      try {
        artwork = await _repository.stageTagArtwork(bytes);
      } catch (_) {
        warnings.add('封面预览暂不可用，其他资料仍可更新。');
      }
    }
    cancellation.check();
    return MusicBatchDraft(
      tags: Map.unmodifiable({
        'title': candidate.title,
        'artist': ?candidate.artist,
        'album': ?candidate.album,
        'genre': ?candidate.genre,
        'year': ?candidate.year,
        'trackNumber': ?candidate.trackNumber,
        'lyrics': ?match.lyrics,
        'metadataProvider': provider.name,
        'externalId': candidate.id,
      }),
      artworkPath: artwork?.path,
      artworkReference: artwork?.reference,
      warnings: List.unmodifiable(warnings),
    );
  }

  Future<MusicTagApplyResult> apply(
    MusicTrack track,
    Map<String, Object?> tags, {
    String? artworkReference,
    bool writeFileTags = false,
    ScanCancellation? cancellation,
  }) => _repository.applyTags(
    track,
    tags,
    artworkReference: artworkReference,
    writeFileTags: writeFileTags,
    cancellation: cancellation,
  );
}
