import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/playback/domain/playback_record.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/emby_video_library_page.dart';
import 'package:reelnest/ui/widgets/scroll_hover_scope.dart';

final _date = DateTime.utc(2026, 10, 10);
final _source = MediaSource(
  id: 's',
  kind: MediaSourceKind.emby,
  name: 'Test',
  location: 'http://fixture.invalid',
  createdAt: _date,
  updatedAt: _date,
);

VideoLibraryEntry _entry(
  String id, {
  String source = 's',
  String? parent,
  bool favorite = false,
  bool watched = false,
  bool watchlist = false,
}) {
  final identity = (sourceId: source, localId: id);
  return VideoLibraryEntry(
    item: IndexedMedia(
      identity: identity,
      title: id,
      type: parent == null ? 'movie' : 'episode',
      bytes: 0,
      modified: _date,
      parentId: parent,
      posterPath: id,
      remote: RemoteMediaMetadata(
        externalId: id,
        libraryId: 'movies',
        favorite: favorite,
      ),
    ),
    record: PlaybackRecord(identity: identity, watched: watched),
    createdAt: _date,
    watchlist: watchlist,
  );
}

void main() {
  // 1x1 fixture pixels model a 172-poster LRU without allocating 256 MiB.
  if (const bool.fromEnvironment('REELNEST_ARTWORK_PAIR')) {
    for (final enabled in [false, true]) {
      testWidgets('paired comparison enabled=$enabled', (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final counts = ArtworkCounters();
        final queue = ArtworkDecodeQueue(counters: counts);
        final pipeline = _Pipeline(queue, maximumBytes: 172 * 4)
          ..useHistory = enabled;
        final controller = ScrollController();
        addTearDown(() {
          controller.dispose();
          pipeline.dispose();
          queue.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
            child: MaterialApp(
              home: Scaffold(
                body: GridView.builder(
                  controller: controller,
                  scrollCacheExtent: ScrollCacheExtent.pixels(48),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisExtent: 300,
                  ),
                  itemCount: 245,
                  itemBuilder: (_, i) => LocalMediaArtwork(
                    source: _source,
                    item: _entry('tile$i').item,
                    eagerPoster: enabled && eagerWallPoster(i, 7),
                    minimumDecodeWidth: posterGridDecodeWidth,
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> drain() async {
          for (var i = 0; i < 50 && pipeline.cache.pendingImageCount > 0; i++) {
            await tester.pump();
            await tester.runAsync(() async {
              await Future<void>.delayed(const Duration(milliseconds: 2));
            });
          }
          await tester.pump();
          expect(pipeline.cache.pendingImageCount, 0);
        }

        await drain();
        for (var step = 0; step < 16; step++) {
          final moving = controller.animateTo(
            step.isEven ? 9000 : 0,
            duration: const Duration(seconds: 1),
            curve: Curves.linear,
          );
          await tester.pump();
          for (var n = 0; n < 51; n++) {
            await tester.pump(const Duration(milliseconds: 20));
            if (pipeline.cache.pendingImageCount > 0) await drain();
          }
          await tester.pumpAndSettle();
          await moving;
          await drain();
          final tiles = tester
              .widgetList<RawImage>(find.byType(RawImage))
              .where((w) => w.image != null)
              .length;
          expect(tiles, greaterThanOrEqualTo(21));
        }
        expect(counts.decoded, lessThanOrEqualTo(16 * 245));
        debugPrint(
          'U1112 enabled=$enabled unique=${pipeline.reads.toSet().length} decoded=${counts.decoded} reads=${pipeline.reads.length} cache=${pipeline.cache.currentSize}',
        );
        await tester.pumpWidget(const SizedBox());
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
    }
  }
  test(
    'snapshot lookups preserve source, parent and refreshed playback state',
    () {
      final original = [
        _entry('show', watchlist: true),
        _entry('episode', parent: 'show', watched: true),
        _entry('episode', source: 'other', parent: 'show'),
        _entry('favorite', favorite: true),
      ];
      final snapshot = EmbyVideoSnapshot(
        source: _source,
        libraries: [],
        entries: original,
      );
      original.clear();
      const show = (sourceId: 's', localId: 'show');
      expect(snapshot.childrenOf(show).single.record.watched, isTrue);
      expect(
        snapshot
            .childrenOf((sourceId: 'other', localId: 'show'))
            .single
            .item
            .identity
            .sourceId,
        'other',
      );
      expect(
        snapshot.entryFor((sourceId: 's', localId: 'episode'))!.record.watched,
        isTrue,
      );
      expect(
        snapshot.entryFor((sourceId: 'missing', localId: 'episode')),
        isNull,
      );
      expect(snapshot.childrenOf((sourceId: 's', localId: 'missing')), isEmpty);
      const destination = (
        sourceId: 's',
        section: EmbyVideoSection.videos,
        libraryId: 'movies',
      );
      expect(snapshot.scope(destination).map((e) => e.item.identity.localId), [
        'show',
        'favorite',
      ]);
      expect(snapshot.scope(destination), same(snapshot.scope(destination)));
      expect(
        snapshot
            .scope((
              sourceId: 's',
              section: EmbyVideoSection.watchlist,
              libraryId: null,
            ))
            .single
            .item
            .identity,
        show,
      );
      expect(
        snapshot
            .scope((
              sourceId: 's',
              section: EmbyVideoSection.favorites,
              libraryId: null,
            ))
            .single
            .item
            .title,
        'favorite',
      );
      expect(() => snapshot.childrenOf(show).clear(), throwsUnsupportedError);
      final refreshed = EmbyVideoSnapshot(
        source: _source,
        libraries: [],
        entries: [_entry('episode', parent: 'show', watched: false)],
      );
      expect(refreshed.childrenOf(show).single.record.watched, isFalse);
      expect(snapshot.childrenOf(show).single.record.watched, isTrue);
    },
  );

  test(
    'large library card lookup reaches the tail without per-card enumeration',
    () {
      final snapshot = EmbyVideoSnapshot(
        source: _source,
        libraries: [],
        entries: List.generate(
          92130,
          (i) => _entry('$i', parent: i.isOdd ? '${i - 1}' : null),
        ),
      );
      final timer = Stopwatch()..start();
      for (var i = 91800; i < 92130; i += 2) {
        final identity = (sourceId: 's', localId: '$i');
        expect(snapshot.entryFor(identity)!.item.title, '$i');
        expect(snapshot.childrenOf(identity).single.item.title, '${i + 1}');
      }
      timer.stop();
      // Diagnostic only: test correctness, never impose a machine-dependent FPS
      // or latency threshold on this synthetic Dart workload.
      debugPrint(
        '92130-entry indexed tail lookup: ${timer.elapsedMicroseconds} us',
      );
    },
  );

  test(
    'poster sizes follow physical display pixels and share nearby buckets',
    () {
      expect(posterDecodeSize(150, 1), (width: 192, height: 288));
      expect(posterDecodeSize(151, 1.25), posterDecodeSize(152, 1.25));
      expect(posterDecodeSize(154, 1.25).width, 256);
      expect(posterDecodeSize(double.infinity, 2).width, 512);
      expect(posterDecodeSize(150, 2), (width: 320, height: 480));
      expect(posterDecodeSize(151, 2), posterDecodeSize(150, 2));
      expect(posterDecodeSize(150, 1, minimumWidth: posterGridDecodeWidth), (
        width: 512,
        height: 768,
      ));
      expect(posterDecodeSize(3000, 2), (width: 2048, height: 3072));
    },
  );

  testWidgets(
    'card to larger detail keeps cached poster until sized image is ready',
    (tester) async {
      final queue = ArtworkDecodeQueue();
      final pipeline = _TransitionPipeline(queue);
      Future<void> waitForPoster(int expectedVariants) async {
        final timeout = Stopwatch()..start();
        while (pipeline.cache.currentSize < expectedVariants &&
            timeout.elapsed < const Duration(seconds: 5)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(pipeline.cache.currentSize, expectedVariants);
        await tester.pump();
      }

      final navigator = GlobalKey<NavigatorState>();
      final item = _entry('poster').item;
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      Widget poster(double width) => Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: width * 1.5,
            child: LocalMediaArtwork(source: _source, item: item),
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
          child: MaterialApp(navigatorKey: navigator, home: poster(100)),
        ),
      );
      await waitForPoster(1);
      expect(find.byType(LocalPosterPlaceholder), findsNothing);
      pipeline.hold = true;
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => poster(300)),
      );
      await tester.pumpAndSettle();
      expect(pipeline.waiting, isTrue);
      expect(find.byType(LocalPosterPlaceholder), findsNothing);
      expect(
        tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((i) => i.image != null),
        isTrue,
      );
      pipeline.ready.complete();
      await waitForPoster(2);
      expect(find.byType(LocalPosterPlaceholder), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remote poster keeps a visible placeholder before its first frame',
    (tester) async {
      final queue = ArtworkDecodeQueue();
      final pipeline = _TransitionPipeline(queue)..hold = true;
      addTearDown(pipeline.dispose);
      addTearDown(queue.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 150,
                height: 225,
                child: LocalMediaArtwork(
                  source: _source,
                  item: _entry('poster').item,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LocalPosterPlaceholder), findsOneWidget);

      pipeline.ready.complete();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(find.byType(LocalPosterPlaceholder), findsNothing);
      final artwork = find.byType(LocalMediaArtwork);
      expect(
        find.descendant(of: artwork, matching: find.byType(Image)),
        findsNothing,
      );
      final raw = find.descendant(of: artwork, matching: find.byType(RawImage));
      expect(tester.widget<RawImage>(raw).image, isNotNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(pipeline.cache.liveImageCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  test('each row starts some posters immediately across grid sizes', () {
    for (var columns = 1; columns <= 20; columns++) {
      for (var row = 0; row < 4; row++) {
        final eager = List.generate(
          columns,
          (i) => eagerWallPoster(row * columns + i, columns),
        ).where((v) => v).length;
        expect(eager, inInclusiveRange(1, (columns + 3) ~/ 4));
      }
    }
  });

  testWidgets('fast return skips transient misses and binds the stopped row', (
    tester,
  ) async {
    final queue = ArtworkDecodeQueue();
    final pipeline = _Pipeline(queue)..defer = true;
    final controller = ScrollController();
    addTearDown(() {
      controller.dispose();
      pipeline.dispose();
      queue.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
        child: MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              itemExtent: 200,
              itemCount: 100,
              itemBuilder: (_, i) => LocalMediaArtwork(
                source: _source,
                item: _entry('tile$i').item,
                eagerPoster: i == 13,
                minimumDecodeWidth: posterGridDecodeWidth,
              ),
            ),
          ),
        ),
      ),
    );
    expect(pipeline.reads, contains('tile0'));
    final moving = controller.animateTo(
      6000,
      duration: const Duration(milliseconds: 500),
      curve: Curves.linear,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(pipeline.keys.any((k) => k.itemId == 'tile12'), isTrue);
    expect(pipeline.reads, contains('tile13'));
    expect(pipeline.reads, isNot(contains('tile12')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 110));
    await moving;
    await tester.pump();
    expect(pipeline.reads, contains('tile30'));
    expect(pipeline.reads, isNot(contains('tile12')));
    final edge = controller.animateTo(
      0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.linear,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 470));
    expect(controller.position.isScrollingNotifier.value, isTrue);
    expect(pipeline.reads, contains('tile4'));
    await tester.pump(const Duration(milliseconds: 40));
    await edge;
    // At 3000 px/s the platform recommends deferral, but the poster
    // travels less than a quarter viewport during the first 48 ms.
    final moderate = controller.animateTo(
      6000,
      duration: const Duration(seconds: 2),
      curve: Curves.linear,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(pipeline.reads, isNot(contains('tile9')));
    await tester.pump(const Duration(milliseconds: 24));
    await tester.pump(const Duration(milliseconds: 26));
    expect(controller.position.isScrollingNotifier.value, isTrue);
    expect(pipeline.reads, contains('tile9'));
    await tester.pump(const Duration(milliseconds: 1400));
    await moderate;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'visible poster matches warmup size and hover retains its artwork subtree',
    (tester) async {
      final queue = ArtworkDecodeQueue();
      final pipeline = _Pipeline(queue);
      addTearDown(pipeline.dispose);
      addTearDown(queue.dispose);
      final item = _entry('poster').item;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 150,
                  height: 225,
                  child: LocalMediaCard(
                    source: _source,
                    item: item,
                    onOpen: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();
      final target = posterDecodeSize(
        150,
        tester.view.devicePixelRatio,
        minimumWidth: posterGridDecodeWidth,
      );
      expect(pipeline.keys.last.width, target.width);
      expect(pipeline.keys.last.height, target.height);
      final before = tester.widget<LocalMediaArtwork>(
        find.byType(LocalMediaArtwork),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byType(LocalMediaCard)));
      await tester.pump();
      expect(
        tester.widget<LocalMediaArtwork>(find.byType(LocalMediaArtwork)),
        same(before),
      );
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('poster hover is cleared while its scroll view is moving', (
    tester,
  ) async {
    final queue = ArtworkDecodeQueue();
    final pipeline = _Pipeline(queue);
    final item = _entry('poster').item;
    var suppressHover = false;
    late StateSetter update;
    addTearDown(pipeline.dispose);
    addTearDown(queue.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Center(
                  child: SizedBox(
                    width: 150,
                    height: 225,
                    child: LocalMediaCard(
                      source: _source,
                      item: item,
                      suppressHover: suppressHover,
                      onOpen: () {},
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    final card = find.byType(LocalMediaCard);
    final scale = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('media-card-hover-scale')),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1.018);

    update(() => suppressHover = true);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);

    update(() => suppressHover = false);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);

    await mouse.moveTo(Offset.zero);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1.018);
    await mouse.removePointer();
  });

  testWidgets('poster hover waits for a quiet period after grid scrolling', (
    tester,
  ) async {
    final queue = ArtworkDecodeQueue();
    final pipeline = _Pipeline(queue);
    final item = _entry('poster').item;
    addTearDown(pipeline.dispose);
    addTearDown(queue.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [embyImagePipelineProvider.overrideWithValue(pipeline)],
        child: MaterialApp(
          home: Scaffold(
            body: ScrollHoverScope(
              child: SizedBox(
                width: 240,
                height: 260,
                child: ListView(
                  key: const ValueKey('poster-scroll-view'),
                  children: [
                    Center(
                      child: SizedBox(
                        width: 150,
                        height: 225,
                        child: LocalMediaCard(
                          source: _source,
                          item: item,
                          onOpen: () {},
                        ),
                      ),
                    ),
                    const SizedBox(height: 420),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final card = find.byType(LocalMediaCard);
    final scale = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('media-card-hover-scale')),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1.018);

    await tester.drag(
      find.byKey(const ValueKey('poster-scroll-view')),
      const Offset(0, -40),
    );
    await tester.pump(const Duration(milliseconds: 180));
    await mouse.moveTo(tester.getCenter(card) + const Offset(1, 0));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);

    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    await mouse.moveTo(Offset.zero);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1.018);
    await mouse.removePointer();
  });
}

class _Pipeline extends ArtworkImagePipeline {
  _Pipeline(ArtworkDecodeQueue queue, {super.maximumBytes})
    : super(decodes: queue);
  final keys = <ArtworkImageKey>[];
  final reads = <String>[];
  bool defer = false, useHistory = false;
  @override
  bool deferRevisit(ArtworkImageKey key) =>
      defer || (useHistory && super.deferRevisit(key));
  @override
  ImageProvider<ArtworkImageKey> image(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) {
    keys.add(key);
    return super.image(key, () async {
      reads.add(key.itemId);
      return base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
    });
  }
}

class _TransitionPipeline extends ArtworkImagePipeline {
  _TransitionPipeline(ArtworkDecodeQueue queue) : super(decodes: queue);
  bool hold = false, waiting = false;
  final ready = Completer<void>();
  @override
  ImageProvider<ArtworkImageKey> image(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) => super.image(key, () async {
    if (hold) {
      waiting = true;
      await ready.future;
    }
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
  });
}
