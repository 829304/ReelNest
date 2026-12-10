import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/home/application/home_search_providers.dart';
import 'package:reelnest/features/home/domain/home_music.dart';
import 'package:reelnest/features/home/domain/home_search.dart';
import 'package:reelnest/features/home/presentation/widgets/home_music_module.dart';
import 'package:reelnest/features/home/presentation/widgets/home_search_results.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';

final _song = MusicTrack(
  identity: (sourceId: 'local', localId: 'track'),
  title: '晚风',
  artist: '测试歌手',
  album: '测试专辑',
  genre: '流行',
  lastPlayedAt: DateTime(2026, 11, 28),
);

MediaSource _source(String id, SourceMediaType type) => MediaSource(
  id: id,
  kind: MediaSourceKind.localFolder,
  name: id,
  location: 'fixture',
  mediaType: type,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  testWidgets('全局搜索按艺人拼音命中歌曲并直接播放，保险库曲目不进入结果', (tester) async {
    final playback = _Playback();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sidebarSourcesProvider.overrideWith(
            (ref) async => [
              _source('local', SourceMediaType.music),
              _source('vault', SourceMediaType.privateCollection),
            ],
          ),
          musicLibraryProvider.overrideWith(
            (ref) async => MusicLibrarySnapshot([
              _song,
              const MusicTrack(
                identity: (sourceId: 'vault', localId: 'same'),
                title: '私密歌曲',
                artist: '测试歌手',
              ),
            ]),
          ),
          homeSearchProvider.overrideWith(
            (ref, key) async => const HomeSearchState(),
          ),
          musicPlaybackProvider.overrideWith(() => playback),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: CustomScrollView(slivers: [HomeSearchResults(query: 'csgs')]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('点击条目立即播放'), findsOneWidget);
    expect(find.text('晚风'), findsOneWidget);
    expect(find.text('私密歌曲'), findsNothing);
    await tester.tap(find.text('晚风'));
    await tester.pump();
    expect(playback.track, _song);
    expect(playback.queue, isNull);
  });

  testWidgets('音乐推荐补齐曲目和歌单入口，选择推荐曲目使用同一队列', (tester) async {
    final playback = _Playback();
    final board = buildHomeMusic([_song], [], DateTime(2026, 11, 29));
    expect(board.recent, [_song]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicPlaybackProvider.overrideWith(() => playback)],
        child: MaterialApp(
          home: Scaffold(body: HomeMusicModule(board: board, recent: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('音乐推荐'), findsOneWidget);
    await tester.tap(find.text('晚风'));
    await tester.pump();
    expect(playback.track, _song);
    expect(playback.queue, [_song]);
  });

  testWidgets('继续听从已索引的远程进度恢复，重复点击当前曲目不重新定位', (tester) async {
    final playback = _Playback();
    const position = Duration(seconds: 52);
    final track = MusicTrack(
      identity: (sourceId: 'emby', localId: 'remote-track'),
      title: '远程曲目',
      remote: true,
      duration: const Duration(minutes: 3),
      lastPlayedAt: DateTime(2026, 11, 28),
      listeningPosition: position,
    );
    final board = buildHomeMusic([track], [], DateTime(2026, 11, 29));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicPlaybackProvider.overrideWith(() => playback)],
        child: MaterialApp(
          home: Scaffold(body: HomeMusicModule(board: board, recent: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text(track.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(track.title));
    await tester.pumpAndSettle();
    expect(playback.playCalls, 1);
    expect(playback.seeks, [position]);
  });

  testWidgets('继续听在双倍字号下支持换页，减少动态效果时保持静止', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tracks = List.generate(
      6,
      (index) => MusicTrack(
        identity: (sourceId: 'local', localId: '$index'),
        title: '歌曲 $index',
        lastPlayedAt: DateTime(2026, 11, 20 - index),
      ),
    );
    final board = buildHomeMusic(tracks, [], DateTime(2026, 11, 29));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: const TextScaler.linear(2),
            ),
            child: child!,
          ),
          home: Scaffold(body: HomeMusicModule(board: board, recent: true)),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    final next = find.byTooltip('下一页曲目');
    final previous = find.byTooltip('上一页曲目');
    expect(previous, findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(previous.hitTestable(), findsOneWidget);
    expect(next, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _Playback extends MusicPlayback {
  MusicTrack? track;
  List<MusicTrack>? queue;
  int playCalls = 0;
  final seeks = <Duration>[];

  @override
  MusicPlaybackState build() => const MusicPlaybackState();

  @override
  Future<void> play(MusicTrack item, {List<MusicTrack>? queue}) async {
    playCalls++;
    track = item;
    this.queue = queue;
    state = MusicPlaybackState(current: item, playing: true);
  }

  @override
  Future<void> seek(Duration position) async => seeks.add(position);
}
