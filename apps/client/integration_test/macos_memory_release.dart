import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/video_fixture.dart';
import 'local_playback_test.dart' as playback;

/// Narrow Release entrypoint for repeatable player lifecycle sampling.
/// It intentionally omits the home suite so RSS readings are attributable to
/// playback window, source switching and fullscreen transitions.
void main(List<String> arguments) {
  if (arguments.isNotEmpty && arguments.first == 'multi_window') {
    playback.main(arguments);
    return;
  }
  if (!Platform.isMacOS || !const bool.fromEnvironment('REELNEST_CLOSE_ONLY')) {
    throw StateError('Requires macOS and REELNEST_CLOSE_ONLY=true');
  }
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('sustained playback lifecycle baseline', (tester) async {
    final root = await Directory.systemTemp.createTemp('reelnest-memory-');
    addTearDown(() => root.delete(recursive: true));
    const seconds = int.fromEnvironment(
      'REELNEST_PLAY_SECONDS',
      defaultValue: 60,
    );
    final file = await createVideoFixture(
      '${root.path}/sample.avi',
      endSecond: seconds + 20,
    );
    await playback.verifySustainedPlayback(tester, file.path);
  });
  playback.main(arguments);
  binding.allTestsPassed.future.then((passed) async {
    stdout.writeln(
      'Memory lifecycle checks: ${binding.results.length}, passed=$passed',
    );
    await stdout.flush();
    exit(passed && binding.results.length == 2 ? 0 : 1);
  });
}
