import 'dart:math';

import 'music_library.dart';

String musicRadioKey(String? text) => text?.trim().toLowerCase() ?? '';

Set<String> musicRadioGenres(MusicTrack track) => {
  for (final genre in (track.genre ?? '').split(', '))
    if (musicRadioKey(genre).isNotEmpty) musicRadioKey(genre),
};

List<MusicTrack> buildMusicRadio(
  MusicTrack seed,
  Iterable<MusicTrack> pool,
  Random random,
) {
  if (seed.remote) return const [];
  final artist = musicRadioKey(seed.artist);
  final genres = musicRadioGenres(seed);
  final distinct = {
    for (final track in pool)
      if (!track.remote && track.identity != seed.identity)
        track.identity: track,
  };
  final available = [
    for (final track in distinct.values)
      (
        track: track,
        weight:
            1 +
            (artist.isNotEmpty && artist == musicRadioKey(track.artist)
                ? 6
                : 0) +
            (musicRadioGenres(track).any(genres.contains) ? 3 : 0),
      ),
  ];
  var total = available.fold(0, (sum, item) => sum + item.weight);
  final result = [seed];
  while (result.length < 60 && available.isNotEmpty) {
    var threshold = random.nextInt(total);
    final index = available.indexWhere(
      (item) => (threshold -= item.weight) < 0,
    );
    final picked = available.removeAt(index);
    total -= picked.weight;
    result.add(picked.track);
  }
  return result;
}
