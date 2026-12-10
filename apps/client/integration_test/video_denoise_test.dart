import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/features/playback/domain/video_color_adjustments.dart';
import 'package:reelnest/features/playback/domain/video_denoise_mode.dart';
import 'package:reelnest/features/playback/domain/video_sharpen_mode.dart';
import 'package:reelnest/player/media_kit_video_engine.dart';
import 'package:reelnest/player/mpv_node_property.dart';
import 'package:reelnest/storage/runtime_storage_paths.dart';

const width = 320, height = 180;

Future<void> _writeNoise(File target) async {
  final data = BytesBuilder(copy: false)
    ..add('YUV4MPEG2 W$width H$height F24:1 Ip A1:1 C420jpeg\n'.codeUnits);
  final random = Random(20261210);
  for (var n = 0; n < 120; n++) {
    final frame = Uint8List(width * height * 3 ~/ 2);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final base = x < width ~/ 2 ? 92 : 152;
        frame[y * width + x] = base + random.nextInt(21) - 10;
      }
    }
    frame.fillRange(width * height, frame.length, 128);
    data
      ..add('FRAME\n'.codeUnits)
      ..add(frame);
  }
  await target.writeAsBytes(data.takeBytes());
}

double _noise(ByteData samples) {
  var total = 0.0, square = 0.0, count = 0;
  for (var y = 25; y < 155; y++) {
    for (var x = 25; x < 130; x++) {
      final sample = samples.getUint8((y * width + x) * 4);
      total += sample;
      square += sample * sample;
      count++;
    }
  }
  return sqrt(square / count - pow(total / count, 2));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final gpu in [true, false]) {
    testWidgets('denoise preserves edges and reduces actual grain (GPU=$gpu)', (
      tester,
    ) async {
      MediaKit.ensureInitialized();
      final temporary = await RuntimeStoragePaths.current.temporary();
      final sandbox = await temporary.createTemp('reelnest-denoise-native-');
      final sample = File(p.join(sandbox.path, 'noise.y4m'));
      final player = Player(
        configuration: const PlayerConfiguration(muted: true),
      );
      final native = player.platform as NativePlayer;
      final engine = MediaKitVideoEngine(
        player: player,
        videoConfiguration: VideoControllerConfiguration(
          enableHardwareAcceleration: gpu,
        ),
      );
      const key = ValueKey('denoise-texture');

      Future<ByteData> pixels() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 400)),
        );
        await tester.pump();
        final bitmap = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage(pixelRatio: 1);
        try {
          return (await bitmap.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        } finally {
          bitmap.dispose();
        }
      }

      try {
        await _writeNoise(sample);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: width.toDouble(),
                  height: height.toDouble(),
                  child: engine.surface(),
                ),
              ),
            ),
          ),
        );
        await engine.open(sample.path, const Duration(seconds: 2));
        expect(
          readMpvNodeProperty(native, 'user-data/reelnest/render-api'),
          gpu ? 'opengl' : 'sw',
        );
        final original = _noise(await pixels());
        final position = double.parse(await native.getProperty('time-pos'));
        expect(original, greaterThan(4));
        var last = original;
        for (final mode in [
          VideoDenoiseMode.light,
          VideoDenoiseMode.medium,
          VideoDenoiseMode.strong,
        ]) {
          await engine.setDenoiseMode(mode);
          final image = await pixels();
          final noise = _noise(image);
          expect(
            noise,
            lessThan(last),
            reason: '${mode.name}: $noise after $last',
          );
          expect(
            image.getUint8((80 * width + 220) * 4) -
                image.getUint8((80 * width + 92) * 4),
            greaterThan(40),
          );
          last = noise;
        }
        await engine.setSharpenMode(VideoSharpenMode.medium);
        await engine.setColorAdjustments(
          const VideoColorAdjustments(brightness: 10),
        );
        await pixels();
        final labels = (readMpvNodeProperty(native, 'vf') as List).map(
          (entry) => (entry as Map)['label'],
        );
        expect(
          labels,
          containsAllInOrder(['reelnest-sharpen', 'reelnest-denoise']),
        );
        expect(await native.getProperty('pause'), 'yes');
        expect(
          double.parse(await native.getProperty('time-pos')),
          closeTo(position, .05),
        );
        await engine.setColorAdjustments(VideoColorAdjustments.neutral);
        await engine.setSharpenMode(VideoSharpenMode.off);
        await engine.setDenoiseMode(VideoDenoiseMode.off);
        expect(_noise(await pixels()), closeTo(original, .4));
        await engine.play();
        await engine.setDenoiseMode(VideoDenoiseMode.medium);
        expect(await native.getProperty('pause'), 'no');
        debugPrint('REELNEST_DENOISE_GPU_$gpu original=$original strong=$last');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await engine.dispose();
        if (await sample.exists()) await sample.delete();
        await sandbox.delete();
      }
    }, skip: !Platform.isWindows);
  }
}
