import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/video_fixture.dart';
import 'home_collections_test.dart' as home;
import 'local_playback_test.dart' as playback;

// Run the AOT test binary directly. Release builds have no VM service for
// flutter drive, and their sandbox cannot host the loopback Emby fixture.
void main(List<String> arguments) {
  if (arguments.isNotEmpty && arguments.first == 'multi_window') {
    playback.main(arguments);
    return;
  }
  if (!Platform.isMacOS || !const bool.fromEnvironment('REELNEST_CLOSE_ONLY')) {
    throw StateError('Requires macOS and REELNEST_CLOSE_ONLY=true');
  }
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  home.main();
  testWidgets('background playback and checkpoint restore', (tester) async {
    final root = await Directory.systemTemp.createTemp('reelnest-background-');
    addTearDown(() => root.delete(recursive: true));
    const seconds = int.fromEnvironment(
      'REELNEST_PLAY_SECONDS',
      defaultValue: 150,
    );
    final file = await createVideoFixture(
      '${root.path}/sample.avi',
      endSecond: seconds + 20,
    );
    await playback.verifySustainedPlayback(tester, file.path);
  });
  playback.main(arguments);
  binding.allTestsPassed.future.then((passed) async {
    stdout.writeln('Release checks: ${binding.results.length}, passed=$passed');
    await stdout.flush();
    exit(passed && binding.results.length == 3 ? 0 : 1);
  });
}
