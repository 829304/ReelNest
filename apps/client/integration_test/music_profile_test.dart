import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/application/emby_music_providers.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/presentation/music_library_page.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('macOS Profile 模拟音乐来源浏览、搜索、队列与返回闭环', (tester) async {
    await windowManager.ensureInitialized();
    await windowManager.setSize(const Size(1150, 800));
    final tracks = [
      MusicTrack(
        identity: (sourceId: 'emby', localId: 'track-1'),
        title: '远程歌曲一',
        artist: '远程艺术家',
        album: '远程专辑',
        duration: const Duration(minutes: 3, seconds: 8),
        lastPlayedAt: DateTime(2026, 11, 20),
        playCount: 4,
        remote: true,
      ),
      MusicTrack(
        identity: (sourceId: 'emby', localId: 'track-2'),
        title: '远程歌曲二',
        artist: '远程艺术家',
        album: '远程专辑',
        duration: const Duration(minutes: 4, seconds: 2),
        remote: true,
      ),
    ];
    final playback = _ProfileMusicPlayback(MusicPlaybackState(queue: tracks));

    await tester.pumpWidget(_musicApp(tracks, playback));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-track-list')), findsOneWidget);
    expect(find.text('远程歌曲一'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('emby-music-tab-albums')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-album-grid')), findsOneWidget);
    await tester.tap(find.text('远程专辑').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('emby-music-play-all')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('emby-music-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('emby-music-tab-songs')));
    await tester.pumpAndSettle();
    // Text input filtering is covered by the widget fixture suite. The macOS
    // Profile run verifies the production window and navigation lifecycle.
    expect(find.byKey(const ValueKey('emby-music-search')), findsOneWidget);
    final trackList = find.byKey(const ValueKey('emby-music-track-list'));
    expect(
      find.descendant(of: trackList, matching: find.text('远程歌曲二')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: trackList, matching: find.text('远程歌曲二')),
    );
    await tester.pump();
    expect(playback.lastPlayed?.title, '远程歌曲二');
    expect(playback.lastQueue, isNull);
    expect(tester.takeException(), isNull);
  });
}

Widget _musicApp(List<MusicTrack> tracks, _ProfileMusicPlayback playback) {
  final now = DateTime(2026, 11, 22);
  return ProviderScope(
    overrides: [
      sidebarSourcesProvider.overrideWith(
        (ref) async => [
          MediaSource(
            id: 'emby',
            kind: MediaSourceKind.emby,
            name: '客厅 Emby',
            location: 'emby://fixture/music',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
      embyMusicLibraryProvider.overrideWith(
        (ref, id) async => MusicLibrarySnapshot(tracks),
      ),
      embyMusicImportProvider.overrideWith((ref, id) async {}),
      embyMusicScanActionProvider.overrideWithValue((_) async {}),
      musicPlaybackProvider.overrideWith(() => playback),
    ],
    child: const MaterialApp(
      home: Scaffold(body: EmbyMusicLibraryPage(sourceId: 'emby')),
    ),
  );
}

class _ProfileMusicPlayback extends MusicPlayback {
  _ProfileMusicPlayback(this.initial);

  final MusicPlaybackState initial;
  MusicTrack? lastPlayed;
  List<MusicTrack>? lastQueue;

  @override
  MusicPlaybackState build() => initial;

  @override
  Future<void> play(MusicTrack track, {List<MusicTrack>? queue}) async {
    lastPlayed = track;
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
