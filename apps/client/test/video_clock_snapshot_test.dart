import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/player/video_engine.dart';

void main() {
  test('clock snapshots compare every reported field including zero input', () {
    const initial = VideoClock();
    final copy = VideoClock();
    expect(initial.sameSnapshot(copy), isTrue);
    for (final changed in const [
      VideoClock(position: Duration(microseconds: 1)),
      VideoClock(duration: Duration(seconds: 5)),
      VideoClock(playing: true),
      VideoClock(buffering: true),
      VideoClock(completed: true),
      VideoClock(volume: 0),
      VideoClock(rate: 1.25),
      VideoClock(warning: 'warning'),
      VideoClock(error: 'error'),
      VideoClock(playingBeforeError: false),
      VideoClock(networkBytesPerSecond: 0),
    ]) {
      expect(initial.sameSnapshot(changed), isFalse);
      expect(changed.sameSnapshot(initial), isFalse);
    }
  });
}
