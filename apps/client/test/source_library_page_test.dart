import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/application/local_library_providers.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/playback/domain/playback_record.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/presentation/music_library_page.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/source_library_page.dart';
import 'package:reelnest/ui/widgets/context_menu_shortcut.dart';

import 'support/test_database.dart';

const _ftpTracks = [
  MusicTrack(
    identity: (sourceId: 'local', localId: 'music/song.flac'),
    title: 'FTP 歌曲',
    networkFile: true,
  ),
  MusicTrack(
    identity: (sourceId: 'other', localId: 'other.flac'),
    title: '其他来源歌曲',
  ),
];

class _PagedLocalRepository extends SourceRepository {
  _PagedLocalRepository({
    this.total = 180,
    this.kind = MediaSourceKind.localFolder,
    this.name = '本地媒体库',
    this.mediaType = SourceMediaType.auto,
  }) : super(database: memoryLibraryDatabase(), adapters: const {});

  final int total;
  final MediaSourceKind kind;
  final String name;
  final SourceMediaType mediaType;
  var resultCalls = 0;
  bool failResults = false;
  Completer<List<VideoLibraryEntry>>? pendingResults;

  late final MediaSource fixtureSource = MediaSource(
    id: 'local',
    kind: kind,
    name: name,
    location: kind == MediaSourceKind.url
        ? 'url://local'
        : kind == MediaSourceKind.ftp
        ? 'ftps://nas.example/Media/'
        : r'C:\fixture\library',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    mediaType: mediaType,
  );

  @override
  Future<List<MediaSource>> sources({bool includeCounts = true}) async => [
    fixtureSource,
  ];

  Future<List<VideoLibraryEntry>> results(VideoLibrarySettings settings) async {
    resultCalls++;
    if (pendingResults case final pending?) return pending.future;
    if (failResults) {
      throw const SourceFailure('分页读取失败');
    }
    return filterVideoLibrary(
      [
        for (var index = 0; index < total; index++)
          VideoLibraryEntry(
            item: IndexedMedia(
              identity: (
                sourceId: fixtureSource.id,
                localId: 'video-$index.mp4',
              ),
              title: index == 1
                  ? '中文电影'
                  : '媒体标题 ${index.toString().padLeft(5, '0')}',
              type: 'movie',
              year: index.isEven ? 2024 : 2025,
              bytes: 1024,
              modified: DateTime(2026),
            ),
            providerRating: index == 1 ? 9.2 : 7.1,
            record: PlaybackRecord(
              identity: (sourceId: 'local', localId: 'video-$index.mp4'),
            ),
            createdAt: DateTime(2026),
            searchTerms: [index == 1 ? '中文电影' : '媒体标题 $index'],
          ),
      ],
      settings,
      .9,
    );
  }
}

void main() {
  Future<void> pumpPage(
    WidgetTester tester,
    _PagedLocalRepository repository, {
    Size physicalSize = const Size(1200, 900),
    double devicePixelRatio = 1,
    bool settle = true,
    bool closeRepository = true,
    List<MusicTrack>? musicTracks,
  }) async {
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (closeRepository) addTearDown(repository.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          if (musicTracks != null)
            musicLibraryProvider.overrideWith(
              (_) async => MusicLibrarySnapshot(musicTracks),
            ),
          localVideoLibraryResultsProvider.overrideWith((ref, query) {
            ref.watch(sourceChangesProvider);
            return repository.results(query.settings);
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SourceLibraryPage(sourceId: 'local')),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('loading and error bodies keep the same stable height', (
    tester,
  ) async {
    final repository = _PagedLocalRepository();
    final pending = Completer<List<VideoLibraryEntry>>();
    repository.pendingResults = pending;
    await pumpPage(tester, repository, settle: false);

    final loading = find.byKey(const ValueKey('source-library-loading'));
    expect(loading, findsOneWidget);
    final loadingHeight = tester.getSize(loading).height;
    expect(loadingHeight, greaterThanOrEqualTo(420));

    pending.completeError(const SourceFailure('分页读取失败'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final error = find.byKey(const ValueKey('source-library-error'));
    expect(error, findsOneWidget);
    expect(tester.getSize(error).height, loadingHeight);
    expect(find.text('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('明确标记的音乐来源进入音乐库而非视频网格', (tester) async {
    final repository = _PagedLocalRepository(mediaType: SourceMediaType.music);
    await pumpPage(tester, repository);

    expect(find.byType(MusicLibraryPage), findsOneWidget);
    expect(find.byType(LocalMediaCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FTP 音乐来源直接打开该来源的歌曲列表', (tester) async {
    final music = _PagedLocalRepository(
      kind: MediaSourceKind.ftp,
      mediaType: SourceMediaType.music,
    );
    await pumpPage(tester, music, musicTracks: _ftpTracks);
    expect(find.text('FTP 歌曲'), findsOneWidget);
    expect(find.text('其他来源歌曲'), findsNothing);
    expect(find.byType(LocalMediaCard), findsNothing);
  });

  testWidgets('自动分类的 FTP 来源可在视频和音乐间切换', (tester) async {
    final automatic = _PagedLocalRepository(
      kind: MediaSourceKind.ftp,
      total: 2,
    );
    await pumpPage(tester, automatic, musicTracks: _ftpTracks);
    expect(find.byType(LocalMediaCard), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('source-library-music')));
    await tester.pumpAndSettle();
    expect(find.text('FTP 歌曲'), findsOneWidget);
    expect(find.text('其他来源歌曲'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('music-back-to-video')));
    await tester.pumpAndSettle();
    expect(find.byType(LocalMediaCard), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh failure retains loaded posters and scroll position', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(total: 600);
    await pumpPage(tester, repository);
    expect(find.byType(LocalMediaCard), findsWidgets);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(420);
    await tester.pump();
    final before = scroll.offset;

    repository.failResults = true;
    repository.traceChanged();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.byType(LocalMediaCard), findsWidgets);
    expect(find.byKey(const ValueKey('source-library-error')), findsNothing);
    expect(scroll.offset, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow controls scroll and Chinese search do not overflow', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(total: 120);
    await pumpPage(tester, repository, physicalSize: const Size(720, 900));
    expect(
      find.byKey(const ValueKey('local-library-filter-scroll')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('local-library-search')),
      '中文',
    );
    await tester.pump(const Duration(milliseconds: 230));
    await tester.pumpAndSettle();
    expect(find.text('中文电影'), findsWidgets);
    expect(find.byType(LocalMediaCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long title, large library, resize and high DPI remain stable', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(
      total: 10000,
      name: '这是一个用于验证长标题截断与高 DPI 布局稳定性的本地媒体资料库名称',
    );
    await pumpPage(
      tester,
      repository,
      physicalSize: const Size(2400, 1800),
      devicePixelRatio: 2,
    );

    final wideGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    expect(
      (wideGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      6,
    );
    expect(find.textContaining('10000 项'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(960, 1050);
    tester.view.devicePixelRatio = 1.5;
    await tester.pumpAndSettle();
    final compactGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    expect(
      (compactGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      3,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('URL and file sources use the same poster grid geometry', (
    tester,
  ) async {
    final fileRepository = _PagedLocalRepository(total: 4);
    await pumpPage(tester, fileRepository, closeRepository: false);
    final fileGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    final fileDelegate =
        fileGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(fileDelegate.crossAxisSpacing, 18);
    expect(fileDelegate.mainAxisSpacing, 16);
    final width = tester.getSize(find.byType(LocalMediaCard).first).width;
    expect(fileDelegate.mainAxisExtent, closeTo(width * 1.5 + 56.4, .01));

    await tester.pumpWidget(const SizedBox());
    await fileRepository.close();
    final urlRepository = _PagedLocalRepository(
      total: 4,
      kind: MediaSourceKind.url,
      name: 'URL 媒体源',
    );
    await pumpPage(tester, urlRepository);
    final urlGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    final urlDelegate =
        urlGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(urlDelegate.crossAxisSpacing, fileDelegate.crossAxisSpacing);
    expect(urlDelegate.mainAxisSpacing, fileDelegate.mainAxisSpacing);
    expect(urlDelegate.mainAxisExtent, fileDelegate.mainAxisExtent);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wall size and list keep selection without reloading entries', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(total: 8);
    await pumpPage(tester, repository);
    final calls = repository.resultCalls;
    final card = find.byType(LocalMediaCard).first;
    final initialWidth = tester.getSize(card).width;
    await tester.drag(
      find.byKey(const ValueKey('library-poster-size')),
      const Offset(50, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(card).width, greaterThan(initialWidth));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('local-library-select')));
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('library-view-toggle'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<LocalMediaCard>(card).listView, isTrue);
    expect(tester.widget<LocalMediaCard>(card).selected, isTrue);
    expect(find.text('已选 1'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<LocalMediaCard>(card).selected, isTrue);
    expect(repository.resultCalls, calls);
  });

  testWidgets('year and score combine and can be cleared with no matches', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(total: 4);
    await pumpPage(tester, repository);
    Future<void> choose(String label) async {
      await tester.tap(find.byKey(const ValueKey('library-refinements')));
      await tester.pumpAndSettle();
      final option = find.ancestor(
        of: find.text(label).last,
        matching: find.byType(CheckedPopupMenuItem<VideoLibrarySettings>),
      );
      await tester.tap(
        option.evaluate().isEmpty ? find.text(label).last : option,
      );
      await tester.pumpAndSettle();
    }

    await choose('2024 年');
    expect(find.byType(LocalMediaCard), findsNWidgets(2));
    await choose('★ 9 分及以上');
    expect(find.byType(LocalMediaCard), findsNothing);
    await choose('清除附加筛选');
    expect(find.byType(LocalMediaCard), findsNWidgets(4));
  });

  testWidgets('selection mode keeps visible selection and exposes batch bar', (
    tester,
  ) async {
    final repository = _PagedLocalRepository(total: 8);
    await pumpPage(tester, repository);
    await tester.tap(find.byKey(const ValueKey('local-library-select')));
    await tester.pump();
    await tester.tap(find.byType(LocalMediaCard).first);
    await tester.pump();
    expect(find.text('已选 1'), findsOneWidget);
    expect(find.text('已看'), findsOneWidget);
    expect(find.text('移出库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('focused context target opens its menu from the Menu key', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MenuAnchor(
            menuChildren: const [MenuItemButton(child: Text('菜单动作'))],
            builder: (_, controller, _) => ContextMenuShortcut(
              controller: controller,
              child: const Focus(
                autofocus: true,
                child: SizedBox(width: 100, height: 100),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('菜单动作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
