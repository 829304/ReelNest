import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/ios_movie_work.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';

IndexedMedia _movie(
  String id,
  String title, {
  int? year,
  int? tmdbId,
  String type = 'movie',
}) => IndexedMedia(
  identity: (sourceId: 'src', localId: id),
  title: title,
  type: type,
  bytes: 1024,
  modified: DateTime(2026, 1, 1),
  year: year,
  remote: RemoteMediaMetadata(externalId: id, tmdbId: tmdbId),
);

void main() {
  test('parses CD, Part, Pt, 上中下 and 第N部 split suffixes', () {
    final cd1 = parseIosMoviePartTitle('大电影 - CD1')!;
    expect(cd1.displayBase, '大电影');
    expect(cd1.label, 'CD1');
    expect(cd1.ordinal, 1);

    final cd2 = parseIosMoviePartTitle('大电影.CD2')!;
    expect(cd2.displayBase, '大电影');
    expect(cd2.label, 'CD2');
    expect(cd2.ordinal, 2);

    final pt1 = parseIosMoviePartTitle('Giant Movie Pt1')!;
    expect(pt1.displayBase, 'Giant Movie');
    expect(pt1.label, 'Pt1');
    expect(pt1.ordinal, 1);

    final part2 = parseIosMoviePartTitle('Giant Movie (Part 2)')!;
    expect(part2.displayBase, 'Giant Movie');
    expect(part2.label, 'Part 2');
    expect(part2.ordinal, 2);

    final partWord = parseIosMoviePartTitle('Giant Movie Part Two')!;
    expect(partWord.label, 'Part 2');
    expect(partWord.ordinal, 2);

    final upper = parseIosMoviePartTitle('大电影（上）')!;
    expect(upper.displayBase, '大电影');
    expect(upper.label, '上');
    expect(upper.ordinal, 1);

    final lower = parseIosMoviePartTitle('大电影 下')!;
    expect(lower.label, '下');
    expect(lower.ordinal, 3);

    final chinese = parseIosMoviePartTitle('大电影 第2部')!;
    expect(chinese.displayBase, '大电影');
    expect(chinese.label, '第2部');
    expect(chinese.ordinal, 2);

    expect(parseIosMoviePartTitle('星际穿越'), isNull);
    expect(parseIosMoviePartTitle('The Part of Me'), isNull);
  });

  test('groups matching CD1/CD2 siblings into one ordered work', () {
    final cd2 = _movie('cd2', '大电影 - CD2', year: 2020, tmdbId: 777);
    final cd1 = _movie('cd1', '大电影 - CD1', year: 2020, tmdbId: 777);
    final unrelated = _movie('other', '大电影 - CD1', year: 2020, tmdbId: 999);
    final differentYear = _movie('year', '大电影 - CD3', year: 2021, tmdbId: 777);
    final work = buildIosMovieWork(cd2, [
      cd1,
      cd2,
      unrelated,
      differentYear,
      _movie('show', '大电影 - CD4', type: 'tvShow', tmdbId: 777),
    ])!;
    expect(work.title, '大电影');
    expect(work.root.identity.localId, 'cd1');
    expect(work.isMultiPart, isTrue);
    expect(work.pieces.map((p) => p.label), ['CD1', 'CD2']);
    expect(work.pieces.map((p) => p.item.identity.localId), ['cd1', 'cd2']);
  });

  test('leaves ordinary movies and ambiguous duplicate parts ungrouped', () {
    expect(parseIosMoviePartTitle('普通电影'), isNull);
    final single = _movie('cd1', '普通电影 - CD1', year: 2020, tmdbId: 5);
    expect(buildIosMovieWork(single, [single]), isNull);

    final entry = _movie('cd2', '大电影 - CD2', year: 2020, tmdbId: 5);
    final cd1a = _movie('cd1a', '大电影 - CD1', year: 2020, tmdbId: 5);
    final cd1b = _movie('cd1b', '大电影 - CD1', year: 2020, tmdbId: 5);
    expect(buildIosMovieWork(entry, [cd1a, cd1b]), isNull);
  });

  _dedupeTests();
}

HomeVideo _card(IndexedMedia item) => HomeVideo(
  source: MediaSource(
    id: item.identity.sourceId,
    kind: MediaSourceKind.emby,
    name: '测试来源',
    location: 'emby://fixture/${item.identity.sourceId}',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  entry: VideoLibraryEntry(
    item: item,
    record: PlaybackRecord(identity: item.identity),
    createdAt: DateTime(2026, 1, 1),
  ),
);

void _dedupeTests() {
  test('dedupes split movie cards while leaving ordinary movies in order', () {
    final cd2 = _card(_movie('cd2', '大电影 - CD2', year: 2020, tmdbId: 777));
    final normal = _card(_movie('normal', '普通电影', year: 2021));
    final cd1 = _card(_movie('cd1', '大电影 - CD1', year: 2020, tmdbId: 777));
    final result = dedupeIosMovieWorkCards([cd2, normal, cd1]);
    expect(result.map((v) => v.item.identity.localId), ['cd1', 'normal']);
  });

  test('does not merge split movie parts from different sources', () {
    final first = _card(_movie('cd1', '大电影 - CD1', year: 2020, tmdbId: 777));
    final secondItem = IndexedMedia(
      identity: (sourceId: 'other', localId: 'cd2'),
      title: '大电影 - CD2',
      type: 'movie',
      bytes: 1024,
      modified: DateTime(2026, 1, 1),
      year: 2020,
      remote: const RemoteMediaMetadata(externalId: 'cd2', tmdbId: 777),
    );
    final result = dedupeIosMovieWorkCards([first, _card(secondItem)]);
    expect(result, hasLength(2));
  });
}
