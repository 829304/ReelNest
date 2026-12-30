// Release-only offline check. Launch separate processes with fixed, adaptive,
// control (minimize/recover), soak (normal vsync) or replay (offscreen).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';

import 'macos_emby_artwork.dart' show footprint;

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS ||
      !const bool.fromEnvironment('REELNEST_ARTWORK_CHECK')) {
    exit(2);
  }
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final replay = args.contains('replay');
  final soaking = replay || args.contains('soak');
  final content = ValueNotifier<Widget>(const SizedBox.shrink());
  var phase = 'startup';
  var rendered = 0;
  var hiddenEvents = 0;
  Future<void> frame(String label) async {
    phase = label;
    // Offscreen replay explicitly pumps test frames. Never do this in the
    // ordinary visibility test or in the application.
    if (replay) {
      binding.scheduleWarmUpFrame();
      await binding.endOfFrame.timeout(const Duration(seconds: 5));
      rendered++;
      return;
    }
    final pending = binding.endOfFrame;
    final started = Stopwatch()..start();
    var visibleMs = 0;
    bool hidden = false;
    while (true) {
      final before = started.elapsedMilliseconds;
      final enabled = binding.framesEnabled;
      if (!enabled && !hidden) {
        hiddenEvents++;
        stdout.writeln(
          'UI110 suspended phase=$label state=${binding.lifecycleState?.name} scheduled=${binding.hasScheduledFrame}',
        );
      }
      hidden = !enabled;
      try {
        await pending.timeout(const Duration(milliseconds: 250));
        break;
      } on TimeoutException {
        if (enabled && binding.framesEnabled) {
          visibleMs += started.elapsedMilliseconds - before;
        }
        if (visibleMs >= 5000 || started.elapsedMilliseconds >= 30000) rethrow;
      }
    }
    rendered++;
  }

  Future<bool> hiddenControl() async {
    await windowManager.ensureInitialized();
    runApp(const SizedBox.shrink());
    await windowManager.show();
    await frame('startup');
    await Future<void>.delayed(const Duration(seconds: 1));
    await frame('visible');
    phase = 'hide';
    try {
      await windowManager.minimize();
      for (var i = 0; i < 30 && binding.framesEnabled; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (binding.framesEnabled) throw StateError('not hidden');
      // Reproduce the old two-wait sequence in a hidden window.
      runApp(const SizedBox.shrink());
      await binding.endOfFrame.timeout(const Duration(seconds: 5));
      phase = 'hidden-second';
      final watch = Stopwatch()..start();
      final second = binding.endOfFrame;
      final stalled = await second
          .then((_) => false)
          .timeout(const Duration(seconds: 5), onTimeout: () => true);
      stdout.writeln(
        'UI110 control blocked=$stalled state=${binding.lifecycleState?.name} enabled=${binding.framesEnabled} scheduled=${binding.hasScheduledFrame}',
      );
      final confirmed =
          stalled &&
          !binding.framesEnabled &&
          binding.lifecycleState == AppLifecycleState.hidden;
      watch.reset();
      await windowManager.restore();
      await windowManager.show();
      await second.timeout(const Duration(seconds: 5));
      stdout.writeln(
        'UI110 control recovered state=${binding.lifecycleState?.name} ms=${watch.elapsedMilliseconds}',
      );
      return confirmed && binding.framesEnabled;
    } finally {
      if (await windowManager.isMinimized()) await windowManager.restore();
    }
  }

  final fixed = args.contains('fixed');
  final counts = ArtworkCounters();
  final queue = ArtworkDecodeQueue(counters: counts);
  const oldLimit = 512 * 1024 * 1024;
  // Match the U11-9 headless budget to separate memory growth from changes
  // in window visibility. Other modes keep the actual lifecycle policy.
  const steady = ArtworkImagePipeline.desktopBase;
  final images = replay
      ? ArtworkImagePipeline(
          decodes: queue,
          maximumBytes: steady,
          backgroundBytes: steady,
          hiddenBytes: steady,
        )
      : ArtworkImagePipeline(
          decodes: queue,
          maximumBytes: fixed ? oldLimit : null,
          initialBytes: fixed ? oldLimit : null,
        );
  // One encoded fixture, separate real image decodes and cache keys.
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const rect = Rect.fromLTWH(0, 0, 512, 768);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, const [
        Color(0xff392630),
        Color(0xffd8a65b),
      ]),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(512, 768);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
      .asUint8List();
  image.dispose();
  picture.dispose();
  int rss = 0, phys = 0, lru = 0;
  void sample() {
    final current = ProcessInfo.currentRss;
    final footprintBytes = footprint() ?? 0;
    if (current > rss) rss = current;
    if (footprintBytes > phys) phys = footprintBytes;
    if (images.cache.currentSizeBytes > lru) {
      lru = images.cache.currentSizeBytes;
    }
  }

  final timer = Timer.periodic(
    const Duration(milliseconds: 50),
    (_) => sample(),
  );
  Future<void> page(int start, int length) async {
    final providers = [
      for (int i = start; i < start + length; i++)
        images.image((
          sourceId: 'fixture',
          itemId: '$i',
          backdrop: false,
          index: 0,
          width: 512,
          height: 768,
          revision: 0,
        ), () async => bytes),
    ];
    await Future.wait(
      providers.map((provider) async {
        final stream = provider.resolve(ImageConfiguration.empty);
        final ready = Completer<void>();
        final listener = ImageStreamListener((info, _) {
          info.dispose();
          ready.complete();
        }, onError: (e, s) => ready.completeError(e, s));
        stream.addListener(listener);
        try {
          await ready.future;
        } finally {
          stream.removeListener(listener);
        }
      }),
    );
    final row = Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          for (final provider in providers)
            Image(
              image: provider,
              width: 96,
              height: 144,
              excludeFromSemantics: true,
            ),
        ],
      ),
    );
    if (soaking) {
      content.value = row;
      await frame('row');
    } else {
      runApp(row);
      await binding.endOfFrame.timeout(const Duration(seconds: 5));
    }
    sample();
  }

  Future<int> scan(int start, int end) async {
    final before = counts.decoded;
    for (int i = start; i < end; i += 6) {
      await page(i, (end - i).clamp(1, 6));
    }
    final added = counts.decoded - before;
    stdout.writeln(
      'UI118 fixed=$fixed start=$start end=$end added=$added limit=${images.cache.maximumSizeBytes} lruPeak=$lru rssPeak=$rss physPeak=$phys',
    );
    return added;
  }

  Future<bool> soak() async {
    await windowManager.ensureInitialized();
    if (replay) {
      await windowManager.hide();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    } else {
      await windowManager.show();
    }
    runApp(
      ValueListenableBuilder<Widget>(
        valueListenable: content,
        builder: (_, child, _) => child,
      ),
    );
    await frame('mounted');
    final watch = Stopwatch()..start();
    int cycles = 0, unexpected = 0;
    bool released = true;
    while (watch.elapsed < const Duration(minutes: 3) || cycles < 100) {
      // Five pages of returning posters and five of new ones per cycle.
      final before = counts.decoded;
      for (var i = 0; i < 10; i++) {
        await page(i < 5 ? i * 6 : 30 + cycles * 30 + (i - 5) * 6, 6);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      unexpected += counts.decoded - before - (cycles == 0 ? 60 : 30);
      content.value = const SizedBox.shrink();
      await frame('unmount');
      await frame('disposeHandles');
      cycles++;
      final c = images.cache;
      released =
          released &&
          c.liveImageCount == 0 &&
          c.pendingImageCount == 0 &&
          counts.streams == c.currentSize;
      if (cycles == 1 || cycles % 10 == 0) {
        stdout.writeln(
          'UI119 cycles=$cycles seconds=${watch.elapsed.inSeconds} active=${c.liveImageCount} pending=${c.pendingImageCount} cached=${c.currentSize} streams=${counts.streams} rss=${ProcessInfo.currentRss} phys=${footprint()} extra=$unexpected',
        );
      }
    }
    images.didHaveMemoryPressure();
    await frame('clear');
    await Future<void>.delayed(const Duration(seconds: 2));
    stdout.writeln(
      'UI119 cleared cycles=$cycles decoded=${counts.decoded} streams=${counts.streams} rss=${ProcessInfo.currentRss} phys=${footprint()} peak=$phys extra=$unexpected released=$released',
    );
    await Future<void>.delayed(const Duration(seconds: 15));
    stdout.writeln(
      'UI110 idle frames=$rendered hidden=$hiddenEvents rss=${ProcessInfo.currentRss} phys=${footprint()}',
    );
    return released && unexpected == 0 && counts.streams == 0 && phys > 0;
  }

  var ok = false;
  try {
    if (args.contains('control')) {
      ok = await hiddenControl();
    } else if (soaking) {
      ok = await soak();
    } else {
      await scan(0, 106);
      final dual = await scan(0, 106);
      await scan(106, 132);
      final firstLoop = await scan(0, 132);
      final loop = await scan(0, 132);
      await scan(132, 300);
      ok =
          dual == 0 &&
          firstLoop == 0 &&
          loop == 0 &&
          phys > 0 &&
          images.cache.pendingImageCount == 0 &&
          (fixed || lru <= 256 * 1024 * 1024);
    }
  } catch (error) {
    stdout.writeln(
      'UI110 phase=$phase enabled=${binding.framesEnabled} scheduled=${binding.hasScheduledFrame} failed=${error.runtimeType} state=${binding.lifecycleState?.name}',
    );
  } finally {
    timer.cancel();
    images.dispose();
    queue.dispose();
  }
  stdout.writeln('UI118 passed=$ok');
  exit(ok ? 0 : 1);
}
