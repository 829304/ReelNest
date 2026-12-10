import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/application/music_batch_tags.dart';
import 'package:reelnest/features/music/application/music_playlists.dart';
import 'package:reelnest/features/music/domain/music_lyrics.dart';
import 'package:reelnest/features/music/domain/music_m3u.dart';
import 'package:reelnest/features/music/domain/music_playlist.dart';
import 'package:reelnest/features/metadata/data/metadata_history_repository.dart';
import 'package:reelnest/features/metadata/data/tmdb_artwork_store.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/features/music/data/music_tag_writer.dart';
import 'package:reelnest/features/music/data/music_batch_lookup.dart';
import 'package:reelnest/features/music/data/music_lookup_client.dart';
import 'package:reelnest/features/music/domain/music_lookup.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const mpv = String.fromEnvironment('REELNEST_MPV_PATH');
  const ffmpeg = String.fromEnvironment('REELNEST_FFMPEG_PATH');
  late Directory directory;
  late SourceRepository sources;
  late MusicRepository music;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reelnest-music-');
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
    );
    music = MusicRepository(
      sources,
      artwork: TmdbArtworkStore(library: () async => directory),
      tagWriter: MusicTagWriter(executable: ffmpeg.isEmpty ? null : ffmpeg),
    );
  });

  tearDown(() async {
    await music.close();
    await sources.close();
    await directory.delete(recursive: true);
  });

  Future<MediaSource> addMusic(Directory folder) => sources.add(
    kind: MediaSourceKind.localFolder,
    name: 'Test music',
    location: folder.path,
    mediaType: SourceMediaType.music,
    minimumFileSize: 0,
  );

  test('music history undoes an older disjoint edit and preserves audio and favorites', () async {
    await _writeWave(directory, 'track.wav', 'Original', 1);
    final file = File(p.join(directory.path, 'track.wav'));
    final original = await file.readAsBytes();
    final source = await addMusic(directory);
    await sources.scan(source.id);
    await music.refreshTags(1);
    final track = (await music.load()).tracks.single;
    final history = MetadataHistoryRepository(sources);
    await music.supplement(track, {'title': 'Edited'});
    final title = (await history.latest(track.identity))!;
    await music.supplement(track, {'title': 'Edited'});
    expect((await history.load()).batches, hasLength(1));

    await music.supplement(track, {'album': 'Other album'});
    await music.setFavorite(track, true);
    await history.undo(title);
    final restored = (await music.load()).tracks.single;
    expect(restored.title, track.title);
    expect(restored.album, 'Other album');
    expect(restored.favorite, isTrue);
    expect(await file.readAsBytes(), original);
    expect((await history.load()).batches.single.fields, ['专辑']);
  });

  test(
    'keeps edited tags and playlists, updates smart results and loads LRC',
    () async {
      await _writeWave(directory, 'first.wav', 'First', 1);
      await _writeWave(directory, 'second.wav', 'Second', 2);
      final source = await addMusic(directory);
      await sources.scan(source.id);
      await music.refreshTags(1);
      final [one, two] = (await music.load()).tracks;
      await File(p.join(directory.path, 'first.lrc')).writeAsString(
        '[offset:+100]\n[00:02.20]第二句\n[00:01.00]第一句\n[00:01.00]译文',
      );
      final lines = parseMusicLyrics((await music.lyrics(one))!);
      expect(lines.first.start, const Duration(milliseconds: 1100));
      expect(lines.first.text, '第一句\n译文');
      await music.supplement(one, {
        'album': '新专辑',
        'trackNumber': 6,
        'lyrics': '索引歌词',
      });
      expect(await music.lyrics(one), contains('第一句'));
      final untouched = File(p.join(directory.path, 'second.wav'));
      final bytes = await untouched.readAsBytes();
      await music.supplement(two, {'lyrics': '[00:00.50]测试歌词'});
      expect(await music.lyrics(two), '[00:00.50]测试歌词');
      expect(await untouched.readAsBytes(), bytes);
      await music.setFavorite(one, true);
      final tracks = (await music.load()).tracks;
      expect(tracks.first.displayAlbum, '新专辑');
      expect(tracks.first.trackNumber, 6);
      expect(tracks.first.favorite, isTrue);
      final container = ProviderContainer(
        overrides: [
          musicRepositoryProvider.overrideWithValue(music),
          sourceRepositoryProvider.overrideWithValue(sources),
        ],
      );
      addTearDown(container.dispose);
      await container.read(musicPlaylistsProvider.future);
      final editor = container.read(musicPlaylistsProvider.notifier);
      await editor.save(
        '手动',
        items: [one.identity, two.identity, one.identity],
      );
      var playlist = (await container.read(musicPlaylistsProvider.future))
          .single;
      await editor.move(playlist.id, two.identity, one.identity);
      playlist = (await container.read(musicPlaylistsProvider.future)).single;
      expect(playlist.resolve(tracks).map((track) => track.title), [
        'Second',
        'First',
      ]);
      await editor.save(
        '收藏',
        rule: (
          filter: MusicPlaylistFilter.favorites,
          days: 7,
          sort: MusicPlaylistSort.title,
          limit: 25,
        ),
      );
      final smart = (await container.read(musicPlaylistsProvider.future))
          .singleWhere((item) => item.name == '收藏');
      expect(smart.resolve(tracks).single.identity, one.identity);
      await music.setFavorite(two, true);
      expect(smart.resolve((await music.load()).tracks).length, 2);

      final paths = await music.localTrackPaths();
      final m3u = exportMusicM3u(playlist.resolve(tracks), paths);
      expect(matchMusicM3u(m3u, directory.path, paths), [
        two.identity,
        one.identity,
      ]);
    },
  );

  test(
    'batch preview requires explicit apply and preserves embedded covers',
    () async {
      final uncovered = await _writeWave(directory, 'plain.wav', 'Plain', 1);
      await _writeWave(directory, 'embedded.wav', 'Embedded', 2, cover: true);
      final originalBytes = await uncovered.readAsBytes();
      final source = await addMusic(directory);
      await sources.scan(source.id);
      await music.refreshTags(1);
      final lookup = _BatchMusicLookup();
      final batch = MusicBatchTags(music, MusicBatchLookup(lookup));
      final [embedded, plain] = await batch.tracks(MusicBatchScope.unmatched);
      expect(embedded.hasEmbeddedArtwork, isTrue);
      expect(
        (await batch.tracks(MusicBatchScope.missingArtwork)).single.identity,
        plain.identity,
      );
      await music.setFavorite(plain, true);
      expect(
        (await batch.tracks(MusicBatchScope.favorites)).single.identity,
        plain.identity,
      );

      final embeddedDraft = await batch.match(
        embedded,
        provider: MusicLookupProvider.iTunes,
        includeLyrics: false,
        cancellation: ScanCancellation(),
      );
      expect(embeddedDraft!.artworkPath, isNull);
      final draft = await batch.match(
        plain,
        provider: MusicLookupProvider.iTunes,
        includeLyrics: true,
        cancellation: ScanCancellation(),
      );
      expect(lookup.artworkRequests, 1);
      expect(draft!.artworkPath, isNotNull);
      expect(draft.artworkPath, isNot(embedded.artworkPath));
      expect((await music.load()).tracks.last.title, 'Plain');
      expect(await music.lyrics(plain), isNull);

      final outcome = await batch.apply(
        plain,
        draft.tags,
        artworkReference: draft.artworkReference,
      );
      expect(outcome.didWriteFile, isFalse);
      expect(await uncovered.readAsBytes(), originalBytes);
      final tracks = (await music.load()).tracks;
      final saved = tracks.singleWhere(
        (track) => track.identity == plain.identity,
      );
      expect(saved.metadataProvider, MusicLookupProvider.iTunes.name);
      expect(saved.title, 'Plain matched');
      expect(saved.artworkPath, draft.artworkPath);
      expect(await music.lyrics(saved), '[00:01.00]测试歌词');
      expect(
        (await batch.tracks(MusicBatchScope.unmatched)).single.identity,
        embedded.identity,
      );

      // A stale draft from another row may not replace an existing embedded cover.
      await batch.apply(
        embedded,
        embeddedDraft.tags,
        artworkReference: draft.artworkReference,
      );
      final updated = (await music.load()).tracks.first;
      expect(updated.identity, embedded.identity);
      expect(updated.artworkPath, embedded.artworkPath);
      expect(updated.hasEmbeddedArtwork, isTrue);
    },
  );

  test(
    'explicit file write updates real FLAC tags and the index after success',
    () async {
      final target = p.join(directory.path, 'fixture.flac');
      final created = await Process.run(ffmpeg, [
        '-nostdin',
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        'sine=d=0.5',
        '-c:a',
        'flac',
        target,
      ]);
      expect(created.exitCode, 0, reason: created.stderr.toString());
      final source = await addMusic(directory);
      await sources.scan(source.id);
      final track = (await music.load()).tracks.single;
      final before = await File(target).readAsBytes();

      final stopped = ScanCancellation()..cancel();
      await expectLater(
        music.applyTags(
          track,
          {'title': 'Stopped'},
          writeFileTags: true,
          cancellation: stopped,
        ),
        throwsA(isA<ScanCancelled>()),
      );
      expect(await File(target).readAsBytes(), before);
      expect((await music.load()).tracks.single.title, track.title);

      final saved = await music.applyTags(track, {
        'title': '正式写回',
        'artist': '测试艺术家',
        'lyrics': '测试歌词',
      }, writeFileTags: true);
      expect(saved.didWriteFile, isTrue);
      expect((await music.load()).tracks.single.title, '正式写回');
      final probe = await Process.run(ffmpeg, [
        '-nostdin',
        '-v',
        'error',
        '-i',
        target,
        '-f',
        'ffmetadata',
        '-',
      ], stdoutEncoding: utf8);
      expect(probe.exitCode, 0, reason: probe.stderr.toString());
      final tags = probe.stdout.toString().toLowerCase();
      expect(tags, contains('title=正式写回'));
      expect(tags, contains('artist=测试艺术家'));
      expect(tags, contains('lyrics=测试歌词'));
    },
    skip: ffmpeg.isEmpty
        ? 'Set REELNEST_FFMPEG_PATH for native tag writing'
        : false,
  );

  test(
    'scans nested files, reads real tags, groups tracks and records history',
    () async {
      final album = await Directory(p.join(directory.path, 'Album folder'))
          .create();
      final track2 = await _writeWave(
        album,
        '02_second.wav',
        'Apple',
        2,
        cover: true,
      );
      await _writeWave(album, '01_first.wav', 'Zebra', 1);
      final source = await addMusic(directory);
      await sources.scan(source.id);

      final before = await music.load();
      expect(before.tracks.map((track) => track.title), ['first', 'second']);
      expect(before.recent, isEmpty);
      await music.refreshTags(1);
      final library = await music.load();
      expect(library.tracks.map((track) => track.title), ['Apple', 'Zebra']);
      final group = library.albums.single;
      expect(group.title, 'Test Album');
      expect(group.subtitle, 'Test Artist');
      expect(group.tracks.map((track) => track.title), ['Zebra', 'Apple']);
      expect(library.artists.single.title, 'Test Artist');
      expect(group.tracks.last.duration, const Duration(seconds: 2));
      final art = File(group.tracks.last.artworkPath!);
      expect(await art.readAsBytes(), _coverPng);
      final key = group.tracks.last.identity;
      expect(key.localId, 'Album folder/02_second.wav');
      expect(
        p.equals((await music.playableTrack(key))!.path, track2.path),
        isTrue,
      );

      await music.recordStarted(key);
      await music.recordStarted(key);
      final recent = (await music.load()).recent.single;
      expect(recent.identity, key);
      expect(recent.playCount, 2);

      await track2.delete();
      expect(await music.playableTrack(key), isNull);
      await sources.scan(source.id);
      expect((await music.load()).recent, isEmpty);
      expect(await music.restoreQueue([key]), isEmpty);
    },
  );

  test(
    'native mpv opens actual local audio and advances and saves its queue',
    () async {
      MediaKit.ensureInitialized(libmpv: mpv);
      await _writeWave(directory, 'first.wav', 'Alpha', 1);
      await _writeWave(directory, 'second.wav', 'Beta', 2, seconds: 8);
      final source = await addMusic(directory);
      await sources.scan(source.id);
      await music.refreshTags(1);
      final library = await music.load();
      var recordingAllowed = false;
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          musicRepositoryProvider.overrideWithValue(music),
          musicBeforePlayProvider.overrideWithValue(
            () async => recordingAllowed,
          ),
        ],
      );
      final player = container.read(musicPlaybackProvider.notifier);
      MusicPlaybackState read() => container.read(musicPlaybackProvider);
      try {
        final tracks = library.tracks;
        await player.setVolume(0);
        await player.play(tracks.first, queue: tracks);
        expect(read().error, '请先关闭视频播放窗口。');
        expect((await music.load()).recent, isEmpty);
        recordingAllowed = true;
        await player.play(tracks.first, queue: tracks);
        expect(read().error, isNull);
        await _waitFor(
          () => read().playing && read().position.inMilliseconds > 0,
        );
        await player.togglePlayback();
        await _waitFor(() => !read().playing);
        await player.seek(const Duration(milliseconds: 1400));
        await player.togglePlayback();
        await _waitFor(
          () =>
              read().current?.identity == tracks.last.identity &&
              read().playing,
        );
        expect(read().duration, const Duration(seconds: 8));
        expect(read().hasPrevious, isTrue);
        expect(read().hasNext, isFalse);
        await player.cycleRepeat();
        expect((await music.load()).recent.map((track) => track.title), [
          'Beta',
          'Alpha',
        ]);

        await player.toggleShuffle();
        await player.close();
        final other = ProviderContainer(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(sources),
            musicRepositoryProvider.overrideWithValue(music),
          ],
        );
        try {
          MusicPlaybackState restored() => other.read(musicPlaybackProvider);
          await _waitFor(() => restored().queue.length == 2);
          expect(restored().volume, 0);
          expect(restored().repeatMode, MusicRepeatMode.all);
          expect(restored().shuffle, isTrue);
        } finally {
          await other.read(musicPlaybackProvider.notifier).close();
          other.dispose();
        }
      } finally {
        await player.close();
        container.dispose();
      }
    },
    skip: mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false,
  );
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 7));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('The native music player did not reach the expected state.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

class _BatchMusicLookup implements MusicLookupClient, MusicLookupArtworkClient {
  int artworkRequests = 0;

  @override
  Future<List<MusicLookupCandidate>> search(
    MusicLookupProvider provider,
    MusicLookupQuery query, {
    ScanCancellation? cancellation,
  }) async => [
    if (provider == MusicLookupProvider.lrclib)
      MusicLookupCandidate(
        id: 'lyrics',
        title: query.title,
        syncedLyrics: '[00:01.00]测试歌词',
      )
    else
      MusicLookupCandidate(
        id: 'song',
        title: '${query.title} matched',
        artist: 'Test Artist',
        album: 'Test Album',
        artworkUri: Uri.https('example.test', '/cover'),
      ),
  ];

  @override
  Future<Uint8List?> fetchArtwork(
    Uri uri, {
    ScanCancellation? cancellation,
  }) async {
    artworkRequests++;
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQq7gEAAIgAWmLr1EGAAAAAElFTkSuQmCC',
    );
  }
}

Future<File> _writeWave(
  Directory directory,
  String filename,
  String title,
  int number, {
  int seconds = 2,
  bool cover = false,
}) async {
  const rate = 16000;
  final format = ByteData(16)
    ..setUint16(0, 1, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint32(4, rate, Endian.little)
    ..setUint32(8, 2 * rate, Endian.little)
    ..setUint16(12, 2, Endian.little)
    ..setUint16(14, 16, Endian.little);
  final wav = _chunk('RIFF', [
    ...'WAVE'.codeUnits,
    ..._chunk('fmt ', format.buffer.asUint8List()),
    ..._chunk('LIST', [
      ...'INFO'.codeUnits,
      ..._chunk('INAM', [...title.codeUnits, 0]),
      ..._chunk('IART', [...'Test Artist'.codeUnits, 0]),
      ..._chunk('IPRD', [...'Test Album'.codeUnits, 0]),
      ..._chunk('ITRK', [...number.toString().codeUnits, 0]),
    ]),
    if (cover) ..._chunk('ID3 ', _id3Cover()),
    ..._chunk('data', Uint8List(2 * rate * seconds)),
  ]);
  return File(p.join(directory.path, filename)).writeAsBytes(wav);
}

List<int> _chunk(String name, List<int> payload) {
  final length = ByteData(4)..setUint32(0, payload.length, Endian.little);
  return [
    ...name.codeUnits,
    ...length.buffer.asUint8List(),
    ...payload,
    if (payload.length.isOdd) 0,
  ];
}

final _coverPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

List<int> _id3Cover() {
  final payload = [0, ...'image/png'.codeUnits, 0, 3, 0, ..._coverPng];
  final frameSize = ByteData(4)..setUint32(0, payload.length);
  final frame = [
    ...'APIC'.codeUnits,
    ...frameSize.buffer.asUint8List(),
    0,
    0,
    ...payload,
  ];
  return [
    ...'ID3'.codeUnits,
    3,
    0,
    0,
    0,
    0,
    frame.length >> 7,
    frame.length & 0x7f,
    ...frame,
  ];
}
