import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/presentation/music_library_page.dart';
import 'package:reelnest/features/music/presentation/music_mini_player_bar.dart';
import 'package:reelnest/features/music/presentation/music_player_page.dart';

void main() {
  testWidgets('展开播放器在短窗和双倍字号下保持控制可见，并定位当前队列曲目', (tester) async {
    await tester.binding.setSurfaceSize(const Size(544, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tracks = List.generate(
      80,
      (i) => MusicTrack(
        identity: (sourceId: 'remote', localId: '$i'),
        title: '很长的曲目标题和副标题$i - 专辑重新录音版本',
        artist: '很长的演唱者艺术家署名',
        remote: true,
      ),
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot([]),
        playback: MusicPlaybackState(
          current: tracks.last,
          queue: tracks,
          duration: const Duration(minutes: 3),
        ),
        textScaler: const TextScaler.linear(2),
        child: const MusicPlayerPage(),
      ),
    );
    await tester.pumpAndSettle();
    final slider = find.byKey(const ValueKey('music-expanded-progress'));
    expect(slider.hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    final current = find.byWidgetPredicate(
      (widget) =>
          widget is ListTile && widget.key == ValueKey(tracks.last.identity),
    );
    expect(current.hitTestable(), findsOneWidget);
    expect(tester.widget<ListTile>(current).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('万首歌曲只创建视口附近的行，滚动时表头固定', (tester) async {
    final tracks = List.generate(
      10000,
      (i) => MusicTrack(
        identity: (sourceId: 'local', localId: '$i.flac'),
        title: '歌曲${i.toString().padLeft(5, '0')}',
      ),
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        child: const MusicLibraryPage(section: MusicLibrarySection.songs),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('歌曲操作').evaluate().length, lessThan(25));
    expect(find.text('歌曲09999'), findsNothing);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(60000);
    await tester.pumpAndSettle();
    expect(find.byTooltip('歌曲操作').evaluate().length, lessThan(30));
    expect(find.text('标题').hitTestable(), findsOneWidget);
    expect(find.text('歌曲00000'), findsNothing);
  });

  testWidgets('从专辑下钻返回恢复网格滚动位置', (tester) async {
    final tracks = List.generate(
      96,
      (i) => MusicTrack(
        identity: (sourceId: 'local', localId: '$i.flac'),
        title: '曲目$i',
        artist: '测试艺人',
        album: '专辑${i.toString().padLeft(3, '0')}',
      ),
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        child: const MusicLibraryPage(section: MusicLibrarySection.albums),
      ),
    );
    await tester.pumpAndSettle();
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position().jumpTo(1780);
    await tester.pumpAndSettle();
    final before = position().pixels;
    final card = find
        .byWidgetPredicate((widget) => widget.key is ValueKey<(String, String)>)
        .hitTestable()
        .first;
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('music-track-list')), findsOneWidget);
    expect(position().pixels, 0);
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(before, 1));
  });

  final tracks = [
    MusicTrack(
      identity: (sourceId: 'local', localId: 'one.mp3'),
      title: '歌曲一',
      artist: '艺术家甲',
      album: '专辑甲',
      duration: const Duration(minutes: 3, seconds: 12),
      lastPlayedAt: DateTime(2026, 11, 20),
    ),
    MusicTrack(
      identity: (sourceId: 'local', localId: 'two.mp3'),
      title: '歌曲二',
      artist: '艺术家甲',
      album: '专辑甲',
      duration: const Duration(minutes: 4, seconds: 5),
    ),
  ];

  testWidgets('来源精选、艺人和曲目标签始终限定当前音乐库', (tester) async {
    final controller = _FakeMusicPlayback(const MusicPlaybackState());
    final snapshot = MusicLibrarySnapshot([
      ...tracks,
      const MusicTrack(
        identity: (sourceId: 'other', localId: 'same'),
        title: '其他来源',
        artist: '艺术家甲',
        album: '专辑甲',
      ),
    ]);
    await tester.pumpWidget(
      _app(
        snapshot: snapshot,
        playbackController: controller,
        child: const MusicLibraryPage(
          section: MusicLibrarySection.albums,
          sourceId: 'local',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放全部'));
    await tester.pump();
    expect(controller.lastQueue, orderedEquals(tracks));
    await tester.tap(find.text('查看专辑'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('music-play-all')), findsOneWidget);
    expect(find.text('其他来源'), findsNothing);
    expect(tester.getTopLeft(find.text('歌曲一')).dx, greaterThan(200));
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('music-tab-artists')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('艺术家甲'));
    await tester.pumpAndSettle();
    expect(find.text('艺人电台'), findsOneWidget);
    expect(find.text('其他来源'), findsNothing);
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('music-tab-songs')));
    await tester.pumpAndSettle();
    expect(find.text('歌曲一'), findsOneWidget);
    expect(find.text('其他来源'), findsNothing);
  });

  testWidgets('窄窗和大字号下可切换专辑、队列与歌曲', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [320.0, 600.0, 1088.0]) {
      tester.view.physicalSize = Size(width, 720);
      await tester.pumpWidget(
        _app(
          snapshot: MusicLibrarySnapshot(tracks),
          textScaler: const TextScaler.linear(2),
          playback: MusicPlaybackState(
            current: tracks.first,
            queue: tracks,
            playing: true,
          ),
          child: const Stack(
            children: [
              Positioned.fill(
                child: MusicLibraryPage(
                  section: MusicLibrarySection.albums,
                  sourceId: 'local',
                ),
              ),
              Positioned(
                bottom: 18,
                left: 24,
                right: 24,
                child: MusicMiniPlayerBar(),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('播放队列').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      expect(find.byType(MusicQueueList), findsOneWidget);
      await tester.tap(find.byTooltip('收起播放队列'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('迷你队列可以移除非当前项，Esc 收起后保持播放', (tester) async {
    final controller = _FakeMusicPlayback(
      MusicPlaybackState(current: tracks.first, queue: tracks, playing: true),
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        playbackController: controller,
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: MusicMiniPlayerBar(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('从队列移除'), findsOneWidget);
    await tester.tap(find.byTooltip('从队列移除'));
    await tester.pumpAndSettle();
    expect(controller.removed, tracks.last);
    expect(find.byType(ListTile), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MusicQueueList), findsNothing);
    expect(find.byTooltip('暂停'), findsOneWidget);
  });

  testWidgets('定时歌词高亮当前行，点击另一行定位到对应时间', (tester) async {
    final controller = _FakeMusicPlayback(
      MusicPlaybackState(
        current: tracks.first,
        queue: tracks,
        position: const Duration(seconds: 16),
      ),
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        playbackController: controller,
        child: const MusicPlayerPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListTile>(find.byKey(const ValueKey('lyric-1'))).selected,
      isTrue,
    );
    await tester.tap(find.text('第三行'));
    await tester.pumpAndSettle();
    expect(controller.seekTarget, const Duration(seconds: 30));
    expect(
      tester.widget<ListTile>(find.byKey(const ValueKey('lyric-2'))).selected,
      isTrue,
    );
  });

  testWidgets('本地歌曲菜单从选中歌曲启动电台，并显示曲库不足提示', (tester) async {
    final playback = _FakeMusicPlayback(const MusicPlaybackState())
      ..radioFailure = const SourceFailure('可播放的本地歌曲不足，无法生成电台。');
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot([tracks.first]),
        playbackController: playback,
        child: const MusicLibraryPage(section: MusicLibrarySection.songs),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('歌曲操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始电台'));
    await tester.pumpAndSettle();
    expect(playback.radioSeed?.identity, tracks.first.identity);
    expect(find.text('可播放的本地歌曲不足，无法生成电台。'), findsOneWidget);
  });

  testWidgets('进入本地艺术家的曲目页后可启动艺人电台', (tester) async {
    final playback = _FakeMusicPlayback(const MusicPlaybackState());
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        playbackController: playback,
        child: const MusicLibraryPage(section: MusicLibrarySection.artists),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('艺人电台'), findsNothing);
    await tester.tap(find.text(tracks.first.displayArtist));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('music-start-artist-radio')));
    await tester.pumpAndSettle();
    expect(playback.radioArtist, tracks.first.artist);
  });

  testWidgets('歌曲页保留原版列布局并支持搜索', (tester) async {
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        child: const MusicLibraryPage(section: MusicLibrarySection.songs),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('music-track-list')), findsOneWidget);
    expect(find.text('歌曲一'), findsOneWidget);
    expect(find.text('艺术家'), findsOneWidget);
    expect(find.text('专辑'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('music-search')), '歌曲二');
    await tester.pump();
    expect(find.text('歌曲一'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('music-track-list')),
        matching: find.text('歌曲二'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('专辑网格可进入分组歌曲并返回', (tester) async {
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        child: const MusicLibraryPage(section: MusicLibrarySection.albums),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('music-album-grid')), findsOneWidget);
    await tester.tap(find.text('专辑甲').first);
    await tester.pumpAndSettle();
    expect(find.text('返回'), findsOneWidget);
    expect(find.text('歌曲一'), findsOneWidget);

    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('music-album-grid')), findsOneWidget);
  });

  testWidgets('迷你播放器呈现当前曲目与播放进度', (tester) async {
    final playback = MusicPlaybackState(
      current: tracks.first,
      queue: tracks,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 3, seconds: 12),
      playing: true,
    );
    final clock = _FakeMusicPlayback(playback);
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        playbackController: clock,
        child: const SizedBox(width: 1000, child: MusicMiniPlayerBar()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('music-mini-player')), findsOneWidget);
    expect(find.text('歌曲一'), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget);
    expect(find.text('3:12'), findsOneWidget);
    expect(find.byKey(const ValueKey('music-play-pause')), findsOneWidget);
    final button = find.byKey(const ValueKey('music-play-pause'));
    final before = tester.widget(button);
    clock.tick(const Duration(seconds: 61));
    await tester.pump();
    expect(find.text('1:01'), findsOneWidget);
    expect(tester.widget(button), same(before));
  });

  testWidgets('底栏可展开独立音乐页、切换队列和收起', (tester) async {
    const track = MusicTrack(
      identity: (sourceId: 'remote', localId: 'song'),
      title: '正在播放的歌曲',
      artist: '歌手',
      remote: true,
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot([]),
        playback: const MusicPlaybackState(current: track, queue: [track]),
        child: const MusicMiniPlayerBar(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('展开音乐播放器'));
    await tester.pumpAndSettle();
    expect(find.text('正在播放'), findsOneWidget);
    expect(find.text('暂无歌词'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byTooltip('播放队列'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.byTooltip('收起音乐播放器'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('music-mini-player')), findsOneWidget);
  });

  testWidgets('来源入口只展示当前来源的歌曲', (tester) async {
    final other = MusicTrack(
      identity: (sourceId: 'other', localId: 'other.mp3'),
      title: '其他来源歌曲',
      artist: '艺术家乙',
    );
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot([...tracks, other]),
        child: const MusicLibraryPage(
          section: MusicLibrarySection.songs,
          sourceId: 'local',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('歌曲一'), findsOneWidget);
    expect(find.text('歌曲二'), findsOneWidget);
    expect(find.text('其他来源歌曲'), findsNothing);
  });

  testWidgets('整库列表播放已在队列的歌曲时保留队列', (tester) async {
    final controller = _FakeMusicPlayback(MusicPlaybackState(queue: tracks));
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        playbackController: controller,
        child: const MusicLibraryPage(section: MusicLibrarySection.songs),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('歌曲一'));
    await tester.pump();
    expect(controller.lastQueue, isNull);
  });

  testWidgets('1088×720 桌面窗口与 200% 文字不溢出', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1672, 1440);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _app(
        snapshot: MusicLibrarySnapshot(tracks),
        textScaler: const TextScaler.linear(2),
        child: const MusicLibraryPage(section: MusicLibrarySection.songs),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('music-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('music-track-list')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _app({
  required MusicLibrarySnapshot snapshot,
  required Widget child,
  MusicPlaybackState playback = const MusicPlaybackState(),
  _FakeMusicPlayback? playbackController,
  TextScaler textScaler = TextScaler.noScaling,
}) => ProviderScope(
  overrides: [
    musicLibraryProvider.overrideWith((ref) async => snapshot),
    musicLyricsProvider.overrideWith(
      (ref, track) async => track.remote
          ? []
          : [
              (start: Duration.zero, text: '第一行'),
              (start: const Duration(seconds: 15), text: '第二行'),
              (start: const Duration(seconds: 30), text: '第三行'),
            ],
    ),
    musicPlaybackProvider.overrideWith(
      () => playbackController ?? _FakeMusicPlayback(playback),
    ),
    musicScanActionProvider.overrideWithValue(({String? sourceId}) async {}),
  ],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: child!,
    ),
    home: Scaffold(body: child),
  ),
);

class _FakeMusicPlayback extends MusicPlayback {
  _FakeMusicPlayback(this.initial);
  final MusicPlaybackState initial;
  List<MusicTrack>? lastQueue;
  MusicTrack? radioSeed;
  String? radioArtist;
  SourceFailure? radioFailure;

  @override
  MusicPlaybackState build() => initial;

  @override
  Future<void> play(MusicTrack track, {List<MusicTrack>? queue}) async {
    lastQueue = queue;
    state = MusicPlaybackState(
      current: track,
      queue: queue ?? [track],
      duration: track.duration ?? Duration.zero,
      playing: true,
    );
  }

  @override
  Future<void> startRadio(MusicTrack seed) async {
    radioSeed = seed;
    if (radioFailure case final error?) throw error;
  }

  @override
  Future<void> startArtistRadio(String artist) async => radioArtist = artist;

  @override
  Future<void> togglePlayback() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> seek(Duration value) async {
    seekTarget = value;
    state = MusicPlaybackState(
      current: state.current,
      queue: state.queue,
      position: value,
    );
  }

  void tick(Duration position) {
    state = MusicPlaybackState(
      current: state.current,
      queue: state.queue,
      playing: state.playing,
      duration: state.duration,
      position: position,
    );
  }

  Duration? seekTarget;
  MusicTrack? removed;
  @override
  Future<void> removeFromQueue(MusicTrack track) async {
    removed = track;
    state = MusicPlaybackState(
      current: state.current,
      queue: state.queue.where((t) => t != track).toList(),
      playing: state.playing,
    );
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> cycleRepeat() async {}

  @override
  Future<void> toggleShuffle() async {}

  @override
  Future<void> stop() async {}
}
