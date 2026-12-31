import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  ArtworkImageKey key(
    String item, {
    String source = 'source',
    int revision = 0,
    int width = 512,
  }) => (
    sourceId: source,
    itemId: item,
    backdrop: false,
    index: 0,
    width: width,
    height: width * 3 ~/ 2,
    revision: revision,
  );
  Future<void> resolve(
    ImageProvider provider, {
    void Function(ImageInfo)? inspect,
  }) async {
    final stream = provider.resolve(ImageConfiguration.empty);
    final done = Completer<void>();
    final listener = ImageStreamListener(
      (image, _) {
        inspect?.call(image);
        image.dispose();
        if (!done.isCompleted) done.complete();
      },
      onError: (Object error, StackTrace? stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
    );
    stream.addListener(listener);
    try {
      await done.future;
    } finally {
      stream.removeListener(listener);
    }
  }

  test(
    'near-cap revisit protects the expanding loop without another decode',
    () async {
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(counters: counts);
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        initialBytes: 32,
        maximumBytes: 48,
      );
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      Future<void> load(String ids) async {
        for (final id in ids.split('')) {
          await resolve(pipeline.image(key(id), () async => png));
        }
      }

      await load('abcdefgh');
      expect(pipeline.cache.maximumSizeBytes, 32);
      await load('h');
      expect(pipeline.cache.maximumSizeBytes, 32);
      await load('a');
      expect(pipeline.cache.maximumSizeBytes, 38);
      await load('iabcdefghi');
      expect(counts.decoded, 9);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.hidden);
      expect(pipeline.cache.maximumSizeBytes, 32);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.resumed);
      expect(pipeline.cache.maximumSizeBytes, 32);
    },
  );

  test(
    'adaptive budget grows only for a reusable working set and resets',
    () async {
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(counters: counts);
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        initialBytes: 12,
        maximumBytes: 20,
      );
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      Future<void> scan(String ids) async {
        for (final id in ids.split('')) {
          await resolve(pipeline.image(key(id), () async => png));
        }
      }

      await scan('abcd');
      expect(pipeline.cache.maximumSizeBytes, 12);
      await scan('abcd');
      expect(counts.decoded, 5);
      expect(pipeline.cache.maximumSizeBytes, 17);
      await scan('abcd');
      expect(counts.decoded, 5);
      pipeline.didHaveMemoryPressure();
      await scan('abcdea');
      expect(pipeline.cache.maximumSizeBytes, 20);
      pipeline.trimIdleArtwork();
      expect(pipeline.cache.maximumSizeBytes, 12);
      await scan('fghijkf');
      expect(pipeline.cache.maximumSizeBytes, 12);
      await scan('ghij');
      expect(pipeline.cache.maximumSizeBytes, 12);
      pipeline.didHaveMemoryPressure();
      expect(pipeline.cache.currentSizeBytes, 0);
      expect(pipeline.cache.maximumSizeBytes, 12);
    },
  );

  test(
    'desktop cap can grow without changing mobile or smaller explicit budgets',
    () {
      final queue = ArtworkDecodeQueue();
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        queue.dispose();
      });
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.iOS,
        TargetPlatform.android,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        final pipeline = ArtworkImagePipeline(decodes: queue);
        final mobile =
            platform == TargetPlatform.iOS ||
            platform == TargetPlatform.android;
        expect(
          pipeline.cache.maximumSizeBytes,
          (mobile ? 512 : 176) * 1024 * 1024,
        );
        pipeline.dispose();
        final small = ArtworkImagePipeline(decodes: queue, maximumBytes: 8);
        expect(small.cache.maximumSizeBytes, 8);
        small.dispose();
      }
    },
  );

  test(
    'desktop speculative reads leave the last eighth for visible tiles',
    () async {
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(counters: counts);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final pipeline = ArtworkImagePipeline(decodes: queue, maximumBytes: 32);
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        pipeline.dispose();
        queue.dispose();
      });
      Future<void> warm(String id) =>
          pipeline.prewarm([(key: key(id), bytes: () async => png)]);
      for (final id in 'abcdef'.split('')) {
        await resolve(pipeline.image(key(id), () async => png));
      }
      await warm('g');
      expect(counts.prewarmed, 1);
      expect(pipeline.cache.currentSizeBytes, 28);
      await warm('h');
      expect(counts.prewarmed, 1);
      expect(pipeline.cache.statusForKey(key('h')).pending, isFalse);
      await resolve(pipeline.image(key('h'), () async => png));
      expect(counts.decoded, 8);
      expect(pipeline.cache.currentSizeBytes, 32);
      expect(pipeline.deferRevisit(key('a')), isFalse);
      expect(pipeline.deferRevisit(key('i')), isFalse);
      await warm('i');
      expect(pipeline.cache.statusForKey(key('a')).keepAlive, isTrue);
      await resolve(pipeline.image(key('i'), () async => png));
      expect(pipeline.deferRevisit(key('a')), isTrue);
      expect(pipeline.deferRevisit(key('a', revision: 2)), isFalse);
      pipeline.didHaveMemoryPressure();
      expect(pipeline.deferRevisit(key('a')), isFalse);
      await warm('i');
      expect(counts.prewarmed, 2);
      expect(pipeline.cache.currentSizeBytes, 4);
    },
  );

  test(
    'visible backlog stops desktop speculation until capacity returns',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(maximum: 1, counters: counts);
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        pipeline.dispose();
        queue.dispose();
      });
      final gate = Completer<void>();
      final active = resolve(
        pipeline.image(key('tile'), () async {
          await gate.future;
          return png;
        }),
      );
      final requests = [(key: key('speculative'), bytes: () async => png)];
      await pipeline.prewarm(requests);
      expect(counts.prewarmed, 0);
      gate.complete();
      await active;
      await pipeline.prewarm(requests);
      expect(counts.prewarmed, 1);
      expect(counts.peakActive, 1);
      expect(counts.peakWaiting, 0);
    },
  );

  test(
    'macOS wall handoff drops surplus, not a live tile or the next owner',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        initialBytes: 32,
        maximumBytes: 48,
      );
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        pipeline.dispose();
        queue.dispose();
      });
      final a = Object(), b = Object();
      expect(pipeline.wallDecodeFloor, 512);
      await resolve(pipeline.image(key('initial'), () async => png));
      pipeline.cache.maximumSizeBytes = 48;
      pipeline.enterWall(a);
      expect(pipeline.cache.maximumSizeBytes, 38);
      expect(pipeline.wallDecodeFloor, 384);
      expect(
        posterDecodeSize(170, 2, minimumWidth: pipeline.wallDecodeFloor).width,
        384,
      );
      expect(
        posterDecodeSize(192, 2, minimumWidth: pipeline.wallDecodeFloor).width,
        448,
      );
      expect(
        posterDecodeSize(256, 2, minimumWidth: pipeline.wallDecodeFloor).width,
        576,
      );
      Future<void> load(String ids) async {
        for (final id in ids.split('')) {
          await resolve(pipeline.image(key(id), () async => png));
        }
      }

      await load('abcdefghai');
      expect(pipeline.cache.maximumSizeBytes, 38);
      pipeline.enterWall(a);
      expect(pipeline.cache.currentSizeBytes, 36);
      final stream = pipeline
          .image(key('b'), () async => png)
          .resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((info, _) => info.dispose());
      stream.addListener(listener);
      await load('abcdefghij');
      expect(pipeline.cache.maximumSizeBytes, lessThanOrEqualTo(38));
      pipeline.enterWall(b);
      expect(pipeline.cache.maximumSizeBytes, 38);
      expect(pipeline.cache.currentSizeBytes, lessThanOrEqualTo(38));
      expect(pipeline.cache.statusForKey(key('b')).live, isTrue);
      stream.removeListener(listener);
      pipeline.leaveWall(a);
      pipeline.didHaveMemoryPressure();
      await load('abcdefghija');
      expect(pipeline.cache.maximumSizeBytes, 32);
      pipeline.leaveWall(b);
      expect(pipeline.wallDecodeFloor, 512);
      pipeline.didHaveMemoryPressure();
      await load('abcdefghija');
      expect(pipeline.cache.maximumSizeBytes, 44);
    },
  );

  test('late failure cannot evict a replacement for the same poster', () async {
    final queue = ArtworkDecodeQueue();
    final pipeline = ArtworkImagePipeline(decodes: queue);
    addTearDown(() {
      pipeline.dispose();
      queue.dispose();
    });
    final gate = Completer<void>();
    final id = key('replace');
    final old = resolve(
      pipeline.image(id, () async {
        await gate.future;
        throw const SourceFailure('late');
      }),
    );
    final failed = expectLater(old, throwsA(isA<SourceFailure>()));
    pipeline.cache.evict(id);
    await resolve(pipeline.image(id, () async => png));
    gate.complete();
    await failed;
    expect(pipeline.cache.statusForKey(id).keepAlive, isTrue);
  });

  test(
    'visible listener promotes a shared prewarm without a second read',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      final gate = Completer<void>();
      final id = key('visible');
      final promoted = <ArtworkImageKey>[];
      final warm = pipeline.prewarm([
        (
          key: id,
          bytes: () async {
            await gate.future;
            return png;
          },
        ),
      ], promote: promoted.add);
      final tile = resolve(
        pipeline.image(id, () async => throw StateError('duplicate')),
      );
      expect(promoted, [id]);
      gate.complete();
      await Future.wait([warm, tile]);
      expect(pipeline.cache.pendingImageCount, 0);
    },
  );

  testWidgets(
    'unfocused wall reuses posters until idle, then releases stream handles',
    (tester) async {
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(counters: counts);
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        maximumBytes: 32,
        backgroundBytes: 8,
        hiddenBytes: 4,
      );
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      Future<void> load(String id) async {
        await tester.runAsync(
          () => resolve(pipeline.image(key(id), () async => png)),
        );
      }

      for (final id in ['a', 'b', 'c']) {
        await load(id);
      }
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 2));
      await load('a');
      expect(counts.decoded, 3);
      expect(counts.memory, 1);
      expect(counts.streams, 3);
      await tester.pump(const Duration(seconds: 12));
      expect(pipeline.cache.currentSizeBytes, 12);
      await tester.pump(const Duration(seconds: 1));
      expect(pipeline.cache.currentSizeBytes, 8);
      expect(counts.streams, 2);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.hidden);
      await tester.pump(const Duration(seconds: 5));
      expect(counts.streams, 1);
      pipeline.didHaveMemoryPressure();
      expect(pipeline.cache.currentSizeBytes, 0);
      expect(counts.streams, 1);
      await tester.pump();
      expect(counts.streams, 0);
    },
  );

  testWidgets(
    'macOS drains evicted image handles once while hidden',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (tester) async {
      final counts = ArtworkCounters();
      final queue = ArtworkDecodeQueue(counters: counts);
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        maximumBytes: 16,
        backgroundBytes: 8,
        hiddenBytes: 4,
      );
      final binding = tester.binding;
      addTearDown(() {
        binding.handleAppLifecycleStateChanged(ui.AppLifecycleState.resumed);
        pipeline.dispose();
        queue.dispose();
      });
      await tester.runAsync(() async {
        for (final id in ['a', 'b', 'c']) {
          await resolve(pipeline.image(key(id), () async => png));
        }
      });
      expect(counts.streams, 3);
      binding.handleAppLifecycleStateChanged(ui.AppLifecycleState.hidden);
      expect(binding.framesEnabled, isFalse);
      await tester.pump(const Duration(seconds: 4));
      expect(counts.streams, 3);
      await tester.pump(const Duration(seconds: 2));
      expect(counts.streams, 1);
      expect(binding.framesEnabled, isFalse);
      var extraFrame = false;
      binding.addPostFrameCallback((_) => extraFrame = true);
      await tester.pump(const Duration(seconds: 6));
      expect(extraFrame, isFalse);
      binding.handleAppLifecycleStateChanged(ui.AppLifecycleState.resumed);
      await tester.pump();
      expect(extraFrame, isTrue);
      expect(pipeline.cache.maximumSizeBytes, 16);
    },
  );

  testWidgets(
    'hidden budget is delayed, cancellable and restores the normal limit',
    (tester) async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        maximumBytes: 16,
        hiddenBytes: 4,
      );
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      await tester.runAsync(() async {
        for (final id in ['a', 'b', 'c']) {
          await resolve(pipeline.image(key(id), () async => png));
        }
      });
      expect(pipeline.cache.currentSizeBytes, 12);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.hidden);
      await tester.pump(const Duration(seconds: 4));
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      expect(pipeline.cache.currentSizeBytes, 12);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.hidden);
      await tester.pump(const Duration(seconds: 5));
      expect(pipeline.cache.currentSizeBytes, 4);
      expect(pipeline.cache.maximumSizeBytes, 4);
      for (final id in ['late1', 'late2']) {
        await tester.runAsync(
          () => resolve(pipeline.image(key(id), () async => png)),
        );
        await tester.pump(const Duration(milliseconds: 550));
      }
      expect(pipeline.cache.currentSizeBytes, 4);
      pipeline.didChangeAppLifecycleState(ui.AppLifecycleState.resumed);
      await tester.runAsync(
        () => resolve(pipeline.image(key('d'), () async => png)),
      );
      expect(pipeline.cache.maximumSizeBytes, 16);
      expect(pipeline.cache.currentSizeBytes, 8);
    },
  );

  test(
    'failed poster batch releases pending keys and allows fresh loads',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      final keys = List.generate(52, (i) => key('failed$i'));
      await Future.wait([
        for (final id in keys)
          expectLater(
            resolve(
              pipeline.image(
                id,
                () async => throw const SourceFailure('offline'),
              ),
            ),
            throwsA(isA<SourceFailure>()),
          ),
      ]);
      expect(pipeline.cache.pendingImageCount, 0);
      expect(pipeline.cache.liveImageCount, 0);
      await resolve(pipeline.image(keys.first, () async => png));
      expect(pipeline.cache.currentSize, 1);
    },
  );

  test(
    'decode permits are FIFO and never exceed the original limit of three',
    () async {
      final queue = ArtworkDecodeQueue();
      final gates = List.generate(7, (_) => Completer<void>());
      final started = <int>[];
      var active = 0, maximum = 0;
      final tasks = [
        for (var i = 0; i < gates.length; i++)
          queue.run(() async {
            started.add(i);
            active++;
            if (active > maximum) maximum = active;
            await gates[i].future;
            active--;
          }),
      ];
      await Future<void>.delayed(Duration.zero);
      expect(started, [0, 1, 2]);
      gates[1].complete();
      await Future<void>.delayed(Duration.zero);
      expect(started, [0, 1, 2, 3]);
      for (final gate in gates) {
        if (!gate.isCompleted) gate.complete();
      }
      await Future.wait(tasks);
      expect(maximum, 3);
      expect(started, [0, 1, 2, 3, 4, 5, 6]);
      queue.dispose();
    },
  );
  test('closing decoder rejects waiting work without running it', () async {
    final queue = ArtworkDecodeQueue(maximum: 1);
    final gate = Completer<void>();
    final active = queue.run(() => gate.future);
    var ran = false;
    final queued = queue.run(() async {
      ran = true;
    });
    final failed = expectLater(queued, throwsStateError);
    queue.dispose();
    gate.complete();
    await active;
    await failed;
    expect(ran, isFalse);
    await expectLater(queue.run(() async {}), throwsStateError);
  });
  test('stable image identity coalesces work and reuses decoded pixels across byte loaders', () async {
    final queue = ArtworkDecodeQueue();
    final pipeline = ArtworkImagePipeline(decodes: queue);
    addTearDown(() {
      pipeline.dispose();
      queue.dispose();
    });
    expect(pipeline.cache.maximumSize, 1800);
    var reads = 0;
    final provider = pipeline.image(key('poster'), () async {
      reads++;
      return png;
    });
    await Future.wait([resolve(provider), resolve(provider)]);
    await resolve(
      pipeline.image(key('poster'), () async {
        reads++;
        return png;
      }),
    );
    expect(reads, 1);
    expect(pipeline.cache.currentSize, 1);
    expect(pipeline.cache.currentSizeBytes, 4);
  });
  test(
    'size preview reuses pixels but never another source or generation',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      await resolve(pipeline.image(key('poster', width: 192), () async => png));
      final preview = pipeline.preview(key('poster', width: 512));
      expect(preview, isNotNull);
      var synchronous = false;
      final stream = preview!.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((image, sync) {
        synchronous = sync;
        image.dispose();
      });
      stream.addListener(listener);
      expect(synchronous, isTrue);
      stream.removeListener(listener);
      expect(pipeline.preview(key('poster', source: 'other')), isNull);
      expect(pipeline.preview(key('poster', revision: 1)), isNull);
      expect(pipeline.preview(key('other-poster')), isNull);
      pipeline.didHaveMemoryPressure();
      expect(pipeline.preview(key('poster')), isNull);
    },
  );

  test(
    'source, revision and decode size each isolate their cached image',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      var reads = 0;
      for (final request in [
        key('poster'),
        key('poster', source: 'other'),
        key('poster', revision: 1),
        key('poster', width: 1024),
      ]) {
        await resolve(
          pipeline.image(request, () async {
            reads++;
            return png;
          }),
        );
      }
      expect(reads, 4);
      expect(pipeline.cache.currentSize, 4);
    },
  );
  test(
    'LRU honors image and byte budgets and releases cache on memory pressure',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(
        decodes: queue,
        maximumBytes: 8,
        maximumImages: 2,
      );
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      var reads = 0;
      Future<void> load(String id) => resolve(
        pipeline.image(key(id), () async {
          reads++;
          return png;
        }),
      );
      await load('a');
      await load('b');
      await load('a');
      await load('c');
      expect(pipeline.cache.currentSize, 2);
      expect(pipeline.cache.currentSizeBytes, lessThanOrEqualTo(8));
      await load('b');
      expect(reads, 4);
      pipeline.trimIdleArtwork(targetBytes: 4);
      expect(pipeline.cache.maximumSizeBytes, 8);
      expect(pipeline.cache.currentSizeBytes, 4);
      await load('b');
      expect(reads, 4);
      await load('c');
      expect(reads, 5);
      expect(pipeline.cache.currentSizeBytes, 8);
      pipeline.didHaveMemoryPressure();
      expect(pipeline.cache.currentSize, 0);
      expect(pipeline.cache.currentSizeBytes, 0);
      await load('a');
      expect(reads, 6);
    },
  );
  test(
    'hidden page stops claiming new artwork and resumes from cache',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      final gate = Completer<void>();
      var visible = true;
      final reads = <int>[];
      final requests = [
        for (var i = 0; i < 8; i++)
          (
            key: key('hidden$i'),
            bytes: () async {
              reads.add(i);
              await gate.future;
              return png;
            },
          ),
      ];
      final batch = pipeline.prewarm(requests, canContinue: () => visible);
      await Future<void>.delayed(Duration.zero);
      expect(reads, hasLength(4));
      visible = false;
      gate.complete();
      await batch;
      expect(reads, hasLength(4));
      await pipeline.prewarm(requests, canContinue: () => visible);
      expect(reads, hasLength(4));
      visible = true;
      await pipeline.prewarm(requests, canContinue: () => visible);
      expect(reads, unorderedEquals(List.generate(8, (i) => i)));
    },
  );

  test(
    'a replacement prewarm window stops enqueueing old offscreen images',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      final gates = List.generate(4, (_) => Completer<void>());
      var oldReads = 0, newReads = 0;
      final old = pipeline.prewarm([
        for (var i = 0; i < 10; i++)
          (
            key: key('old$i'),
            bytes: () async {
              oldReads++;
              if (i < 4) await gates[i].future;
              return png;
            },
          ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(oldReads, 4);
      final latest = pipeline.prewarm([
        (
          key: key('latest'),
          bytes: () async {
            newReads++;
            return png;
          },
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(newReads, 0);
      for (final gate in gates) {
        gate.complete();
      }
      await Future.wait([old, latest]);
      expect(oldReads, 4);
      expect(newReads, 1);
      var additional = 0;
      await resolve(
        pipeline.image(key('latest'), () async {
          additional++;
          return png;
        }),
      );
      expect(additional, 0);
    },
  );
  test(
    'decoded posters preserve aspect ratio and never upscale small originals',
    () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xFF00AACC), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final original = await picture.toImage(16, 8);
      final bytes = (await original.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      original.dispose();
      picture.dispose();
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      addTearDown(() {
        pipeline.dispose();
        queue.dispose();
      });
      await resolve(
        pipeline.image(key('wide', width: 4), () async => bytes),
        inspect: (image) {
          expect(image.image.width, 4);
          expect(image.image.height, 2);
        },
      );
      await resolve(
        pipeline.image(key('wide', width: 32), () async => bytes),
        inspect: (image) {
          expect(image.image.width, 16);
          expect(image.image.height, 8);
        },
      );
    },
  );
  test(
    'detached artwork drops late source shutdown only after disposal',
    () async {
      final queue = ArtworkDecodeQueue();
      final pipeline = ArtworkImagePipeline(decodes: queue);
      final gate = Completer<void>();
      final stream = pipeline
          .image(key('closed-source'), () async {
            await gate.future;
            throw const MediaLibraryClosed();
          })
          .resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((image, _) => image.dispose());
      stream.addListener(listener);
      stream.removeListener(listener);
      pipeline.dispose();
      queue.dispose();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(pipeline.cache.pendingImageCount, 0);
    },
  );
  test('disposed cache discards late image and leaves no decoded or pending entries', () async {
    final queue = ArtworkDecodeQueue();
    final pipeline = ArtworkImagePipeline(decodes: queue);
    final gate = Completer<void>();
    final work = resolve(
      pipeline.image(key('late'), () async {
        await gate.future;
        return png;
      }),
    );
    final error = expectLater(work, throwsStateError);
    pipeline.dispose();
    gate.complete();
    await error;
    expect(pipeline.cache.currentSize, 0);
    expect(pipeline.cache.pendingImageCount, 0);
    expect(pipeline.cache.liveImageCount, 0);
    queue.dispose();
  });
}
