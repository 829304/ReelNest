import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/presentation/music_seek_bar.dart';

const _slider = ValueKey('music-test-seek');
const _first = (sourceId: 'local', localId: 'first');
const _second = (sourceId: 'local', localId: 'second');

void main() {
  testWidgets('拖动只预览，松手一次 seek，晚到的时钟不拉回进度', (tester) async {
    final calls = <Duration>[];
    await tester.pumpWidget(_surface(_first, 10, calls));
    final seek = find.byKey(_slider);
    final start = tester.getCenter(seek);
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(35, 0));
    await tester.pump();
    await drag.moveBy(const Offset(65, 0));
    await tester.pump();
    expect(calls, isEmpty);
    final preview = tester.widget<Slider>(seek).value;
    await drag.up();
    await tester.pump();
    expect(calls, [Duration(milliseconds: preview.round())]);
    await tester.pumpWidget(_surface(_first, 11, calls));
    expect(tester.widget<Slider>(seek).value, closeTo(preview, 1));
    await tester.pumpWidget(_surface(_first, preview / 1000, calls));
    await tester.pumpWidget(_surface(_first, preview / 1000 + 1, calls));
    expect(tester.widget<Slider>(seek).value, closeTo(preview + 1000, 1));
  });

  testWidgets('拖动期间切歌后释放不会跳转新曲目', (tester) async {
    final calls = <Duration>[];
    await tester.pumpWidget(_surface(_first, 10, calls));
    final seek = find.byKey(_slider);
    final drag = await tester.startGesture(tester.getCenter(seek));
    await drag.moveBy(const Offset(80, 0));
    await tester.pump();
    await tester.pumpWidget(_surface(_second, 0, calls));
    await drag.up();
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(tester.widget<Slider>(seek).value, 0);
  });
}

Widget _surface(MediaIdentity id, num seconds, List<Duration> calls) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 430,
            child: MusicSeekBar(
              sliderKey: _slider,
              identity: id,
              position: Duration(milliseconds: (seconds * 1000).round()),
              duration: const Duration(minutes: 3),
              enabled: true,
              onSeek: (position) async => calls.add(position),
              layout: (slider, _) => slider,
            ),
          ),
        ),
      ),
    );
