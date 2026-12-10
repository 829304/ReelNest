import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/application/emby_music_providers.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/presentation/music_library_page.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';

void main() {
  final tracks = [
    MusicTrack(
      identity: (sourceId: 'emby', localId: 'audio-1'),
      title: '远程歌曲一',
      artist: '远程艺术家',
      album: '远程专辑',
      duration: const Duration(minutes: 3, seconds: 8),
      lastPlayedAt: DateTime(2026, 11, 20),
      playCount: 4,
      remote: true,
    ),
    MusicTrack(
      identity: (sourceId: 'emby', localId: 'audio-2'),
      title: '远程歌曲二',
      artist: '远程艺术家',
      album: '远程专辑',
      duration: const Duration(minutes: 4, seconds: 2),
      remote: true,
    ),
  ];

  testWidgets('远程音乐页按原版在页内切换分区并进入专辑', (tester) async {
    await tester.pumpWidget(_app(MusicLibrarySnapshot(tracks)));
    await tester.pumpAndSettle();

    expect(find.text('客厅 Emby · 2 首'), findsOneWidget);
    expect(find.byKey(const ValueKey('emby-music-track-list')), findsOneWidget);
    expect(find.text('远程歌曲一'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('emby-music-tab-albums')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-album-grid')), findsOneWidget);
    expect(find.text('客厅 Emby · 1 张'), findsOneWidget);

    await tester.tap(find.text('远程专辑').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('emby-music-play-all')), findsOneWidget);
    expect(find.text('远程歌曲二'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('emby-music-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-album-grid')), findsOneWidget);
  });

  testWidgets('搜索只过滤当前远程来源且最近播放保持独立空态', (tester) async {
    await tester.pumpWidget(_app(MusicLibrarySnapshot(tracks)));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('emby-music-search')),
      '歌曲二',
    );
    await tester.pump();
    expect(find.text('远程歌曲一'), findsNothing);
    expect(find.text('远程歌曲二'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('emby-music-search')), '');
    await tester.tap(find.byKey(const ValueKey('emby-music-tab-recent')));
    await tester.pumpAndSettle();
    expect(find.text('远程歌曲一'), findsOneWidget);
    expect(find.text('远程歌曲二'), findsNothing);
    expect(find.text('客厅 Emby · 1 首'), findsOneWidget);
  });

  testWidgets('远程整库歌曲已在队列时保留现有队列', (tester) async {
    final playback = _FakeMusicPlayback(MusicPlaybackState(queue: tracks));
    await tester.pumpWidget(
      _app(MusicLibrarySnapshot(tracks), playback: playback),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('远程歌曲一'));
    await tester.pump();
    expect(playback.lastQueue, isNull);
  });

  testWidgets('远程歌曲菜单不提供本地电台', (tester) async {
    await tester.pumpWidget(_app(MusicLibrarySnapshot(tracks)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    expect(find.text('添加到队列'), findsOneWidget);
    expect(find.text('开始电台'), findsNothing);
  });

  testWidgets('1088×720 与 200% 文字下控制栏不溢出', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2176, 1440);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _app(
        MusicLibrarySnapshot(tracks),
        textScaler: const TextScaler.linear(2),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('emby-music-control-bar')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('emby-music-search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _app(
  MusicLibrarySnapshot snapshot, {
  _FakeMusicPlayback? playback,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final now = DateTime(2026, 11, 22);
  return ProviderScope(
    overrides: [
      sidebarSourcesProvider.overrideWith(
        (ref) async => [
          MediaSource(
            id: 'emby',
            kind: MediaSourceKind.emby,
            name: '客厅 Emby',
            location: 'emby://fixture/user',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
      embyMusicLibraryProvider.overrideWith((ref, id) async => snapshot),
      embyMusicImportProvider.overrideWith((ref, id) async {}),
      embyMusicScanActionProvider.overrideWithValue((_) async {}),
      musicPlaybackProvider.overrideWith(
        () => playback ?? _FakeMusicPlayback(const MusicPlaybackState()),
      ),
    ],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: textScaler),
        child: const Scaffold(body: EmbyMusicLibraryPage(sourceId: 'emby')),
      ),
    ),
  );
}

class _FakeMusicPlayback extends MusicPlayback {
  _FakeMusicPlayback(this.initial);

  final MusicPlaybackState initial;
  List<MusicTrack>? lastQueue;

  @override
  MusicPlaybackState build() => initial;

  @override
  Future<void> play(MusicTrack track, {List<MusicTrack>? queue}) async {
    lastQueue = queue;
    state = MusicPlaybackState(
      current: track,
      queue: queue ?? state.queue,
      duration: track.duration ?? Duration.zero,
      playing: true,
    );
  }

  @override
  Future<void> togglePlayback() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> seek(Duration value) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> cycleRepeat() async {}

  @override
  Future<void> toggleShuffle() async {}

  @override
  Future<void> stop() async {}
}
