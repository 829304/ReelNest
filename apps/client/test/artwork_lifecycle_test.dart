import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';

void main() {
  const extended = bool.fromEnvironment('REELNEST_ARTWORK_SOAK');
  testWidgets('repeated grid disposal retains only bounded cache entries', (
    tester,
  ) async {
    final counts = ArtworkCounters();
    final queue = ArtworkDecodeQueue(counters: counts);
    final images = ArtworkImagePipeline(
      decodes: queue,
      maximumBytes: 176 * 1024 * 1024,
    );
    addTearDown(() {
      images.dispose();
      queue.dispose();
    });
    final bytes = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff613e2a), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(512, 768);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
            .asUint8List();
      } finally {
        image.dispose();
        picture.dispose();
      }
    }))!;
    final watch = Stopwatch()..start();
    int cycles = 0;
    do {
      for (int i = 0; i < 10; i++) {
        final start = i < 5 ? i * 6 : 30 + cycles * 30 + (i - 5) * 6;
        final batch = [
          for (int j = start; j < start + 6; j++)
            (
              key: (
                sourceId: 'fixture',
                itemId: '$j',
                backdrop: false,
                index: 0,
                width: 512,
                height: 768,
                revision: 0,
              ),
              bytes: () async => bytes,
            ),
        ];
        await tester.runAsync(() => images.prewarm(batch));
        await tester.pumpWidget(
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.ltr,
              children: [
                for (final r in batch)
                  Image(
                    image: images.image(r.key, r.bytes),
                    width: 96,
                    height: 144,
                    excludeFromSemantics: true,
                  ),
              ],
            ),
          ),
        );
        if (extended) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)),
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      cycles++;
      final cache = images.cache;
      expect(cache.liveImageCount, 0);
      expect(cache.pendingImageCount, 0);
      expect(counts.streams, cache.currentSize);
      expect(cache.currentSizeBytes, lessThanOrEqualTo(cache.maximumSizeBytes));
      expect(counts.decoded, 30 + 30 * cycles);
      if (extended && (cycles == 1 || cycles % 10 == 0)) {
        debugPrint(
          'UI119 cycles=$cycles streams=${counts.streams} decoded=${counts.decoded} rss=${ProcessInfo.currentRss}',
        );
      }
    } while (extended
        ? watch.elapsed < const Duration(minutes: 2)
        : cycles < 4);
    images.didHaveMemoryPressure();
    await tester.pump();
    expect(counts.streams, 0);
    if (extended) {
      debugPrint(
        'UI119 cleared cycles=$cycles seconds=${watch.elapsed.inSeconds} decoded=${counts.decoded} streams=${counts.streams} rss=${ProcessInfo.currentRss}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
