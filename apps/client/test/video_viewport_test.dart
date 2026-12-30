import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/player/video_viewport.dart';

void main() {
  const settle = Duration(milliseconds: 80);
  const size = Size(800, 450);
  late VideoViewport viewport;
  late List<VideoPixelSize?> calls;
  late List<Object> errors;
  Future<void> Function()? gate;

  test('window bootstrap and layout share physical pixel rounding', () {
    expect(VideoViewport.pixels(Size.zero, 1), isNull);
    expect(VideoViewport.pixels(Size.infinite, 1), isNull);
    expect(VideoViewport.pixels(const Size(1120, 630), 1), (1120, 630));
    expect(
      VideoViewport.pixels(const Size(1120, 630), 2),
      VideoViewport.pixels(const Size(2240, 1260), 1),
    );
    expect(VideoViewport.pixels(const Size(16384, 8192), 1), (8192, 4096));
  });

  void setup({bool fast = true}) {
    calls = [];
    errors = [];
    gate = null;
    viewport = VideoViewport(
      ({width, height}) async {
        calls.add(width == null ? null : (width, height!));
        await gate?.call();
      },
      (error, stack) => errors.add(error),
      fastStart: fast,
    );
  }

  testWidgets('refresh changes reuse pixels, scale changes resize once', (
    tester,
  ) async {
    setup();
    final display = tester.view.display;
    addTearDown(display.resetRefreshRate);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    display.refreshRate = 60;
    await tester.pumpWidget(
      MediaQuery.fromView(
        view: tester.view,
        child: LayoutBuilder(
          builder: (context, constraints) {
            viewport.layoutForView(context, size);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump(Duration.zero);
    expect(calls, [(800, 450)]);
    for (final hz in [120.0, 59.94, 60.0]) {
      display.refreshRate = hz;
      await tester.pump();
      viewport.layout(size, 1);
      await tester.pump(settle);
    }
    expect(calls, hasLength(1));
    for (final scale in [2.0, 1.0]) {
      tester.view.devicePixelRatio = scale;
      await tester.pump();
      await tester.pump(settle);
    }
    expect(calls, [(800, 450), (1600, 900), (800, 450)]);
    await viewport.close();
  });

  testWidgets(
    'normal start coalesces drag, ignores invalid sizes and caps pixels',
    (tester) async {
      setup(fast: false);
      viewport.layout(size, 1);
      await tester.pump(const Duration(milliseconds: 79));
      expect(calls, isEmpty);
      viewport.layout(size, 2);
      viewport.layout(size, 20);
      viewport.layout(Size.zero, 1);
      viewport.layout(Size.infinite, 1);
      viewport.layout(size, double.nan);
      await tester.pump(settle);
      expect(calls, [(8192, 4608)]);
      viewport.layout(size, 1);
      await viewport.close();
      await tester.pump(settle);
      expect(calls, hasLength(1));
    },
  );

  testWidgets('only a distinct rotated source resets a submitted target', (
    tester,
  ) async {
    setup();
    viewport.layout(size, 1);
    await tester.pump(Duration.zero);
    viewport.source(1280, 720, 0);
    await tester.pump(settle);
    viewport.source(1280, 720, 180);
    viewport.source(720, 1280, 90);
    viewport.source(null, 720, 0);
    await tester.pump(settle);
    expect(calls, [(800, 450), null, (800, 450)]);
    viewport.source(1280, 720, 90);
    await tester.pump(settle);
    expect(calls, hasLength(5));
    await viewport.close();
  });
  testWidgets('a pending reset never reapplies an obsolete target', (
    tester,
  ) async {
    setup();
    viewport.layout(size, 1);
    await tester.pump(Duration.zero);
    final wait = Completer<void>();
    gate = () => wait.future;
    viewport.source(1280, 720, 0);
    await tester.pump(settle);
    viewport.layout(size, 2);
    wait.complete();
    await tester.pump(settle);
    expect(calls, [(800, 450), null, (1600, 900)]);
    await viewport.close();
  });

  testWidgets('in-flight resize can return to previous pixels', (tester) async {
    setup();
    viewport.layout(size, 1);
    await tester.pump(Duration.zero);
    final wait = Completer<void>();
    gate = () => wait.future;
    viewport.layout(size, 2);
    await tester.pump(settle);
    viewport.layout(size, 1);
    await tester.pump(settle);
    wait.complete();
    await tester.pump();
    expect(calls, [(800, 450), (1600, 900), (800, 450)]);
    await viewport.close();
  });

  testWidgets('close during reset stops submission and waits for the channel', (
    tester,
  ) async {
    setup();
    final wait = Completer<void>();
    gate = () => wait.future;
    viewport.source(1280, 720, 0);
    viewport.layout(size, 1);
    await tester.pump(Duration.zero);
    final closing = viewport.close();
    wait.complete();
    await closing;
    expect(calls, [null]);
  });

  testWidgets('failed requests can retry on the next layout', (tester) async {
    setup();
    gate = () => throw StateError('resize');
    viewport.layout(size, 1);
    await tester.pump(Duration.zero);
    expect(errors.single, isA<StateError>());
    gate = null;
    viewport.layout(size, 1);
    await tester.pump(settle);
    expect(calls, [(800, 450), null, (800, 450)]);
    await viewport.close();
  });
}
