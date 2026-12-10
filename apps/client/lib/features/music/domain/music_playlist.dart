import '../../../domain/media_source.dart';
import 'music_library.dart';

enum MusicPlaylistFilter {
  any('全部'),
  favorites('喜欢'),
  recentlyPlayed('最近播放'),
  neverPlayed('从未播放');

  const MusicPlaylistFilter(this.label);
  final String label;
}

enum MusicPlaylistSort {
  dateAdded('最近加入'),
  playCount('最常播放'),
  lastPlayed('最近播放'),
  title('歌曲名'),
  artist('艺术家'),
  year('年份');

  const MusicPlaylistSort(this.label);
  final String label;
}

typedef MusicPlaylistRule = ({
  MusicPlaylistFilter filter,
  int days,
  MusicPlaylistSort sort,
  int limit,
});

const defaultMusicPlaylistRule = (
  filter: MusicPlaylistFilter.any,
  days: 0,
  sort: MusicPlaylistSort.dateAdded,
  limit: 0,
);

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.name,
    this.items = const [],
    this.rule,
  });

  final String id, name;
  final List<MediaIdentity> items;
  final MusicPlaylistRule? rule;

  List<MusicTrack> resolve(Iterable<MusicTrack> candidates, {DateTime? now}) {
    final rules = rule;
    if (rules == null) {
      final indexed = {for (final track in candidates) track.identity: track};
      return [for (final id in items) ?indexed[id]];
    }
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: rules.days));
    final matches = candidates.where((track) {
      if (rules.days > 0 && (track.addedAt?.isBefore(cutoff) ?? true)) {
        return false;
      }
      return switch (rules.filter) {
        MusicPlaylistFilter.any => true,
        MusicPlaylistFilter.favorites => track.favorite,
        MusicPlaylistFilter.recentlyPlayed => track.lastPlayedAt != null,
        MusicPlaylistFilter.neverPlayed => track.playCount == 0,
      };
    }).toList();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    matches.sort((a, b) {
      final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      final result = switch (rules.sort) {
        MusicPlaylistSort.dateAdded => (b.addedAt ?? epoch).compareTo(
          a.addedAt ?? epoch,
        ),
        MusicPlaylistSort.playCount => b.playCount.compareTo(a.playCount),
        MusicPlaylistSort.lastPlayed => (b.lastPlayedAt ?? epoch).compareTo(
          a.lastPlayedAt ?? epoch,
        ),
        MusicPlaylistSort.title => title,
        MusicPlaylistSort.artist => (a.artist ?? '').toLowerCase().compareTo(
          (b.artist ?? '').toLowerCase(),
        ),
        MusicPlaylistSort.year => (b.year ?? 0).compareTo(a.year ?? 0),
      };
      if (result != 0) return result;
      if (title != 0) return title;
      final source = a.identity.sourceId.compareTo(b.identity.sourceId);
      return source != 0
          ? source
          : a.identity.localId.compareTo(b.identity.localId);
    });
    return rules.limit == 0 ? matches : matches.take(rules.limit).toList();
  }
}
