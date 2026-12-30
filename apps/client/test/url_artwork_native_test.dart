import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/features/sources/data/custom_artwork_importer.dart';
import 'package:reelnest/features/playback/domain/video_frame_preview.dart';

import 'support/transient_access_fixture.dart';

Uint8List _bmp() {
  final out = ByteData(62);
  out.setUint16(0, 0x4d42, Endian.little);
  out.setUint32(2, 62, Endian.little);
  out.setUint32(10, 54, Endian.little);
  out.setUint32(14, 40, Endian.little);
  out.setInt32(18, 2, Endian.little);
  out.setInt32(22, 1, Endian.little);
  out.setUint16(26, 1, Endian.little);
  out.setUint16(28, 24, Endian.little);
  // Intentionally all black: custom artwork is not a video black-frame retry.
  return out.buffer.asUint8List();
}

Uint8List _tiff() {
  final out = ByteData(124);
  out.setUint16(0, 0x4949, Endian.little);
  out.setUint16(2, 42, Endian.little);
  out.setUint32(4, 8, Endian.little);
  out.setUint16(8, 9, Endian.little);
  final tags = [
    (256, 4, 2),
    (257, 4, 1),
    (258, 3, 8),
    (259, 3, 1),
    (262, 3, 1),
    (273, 4, 122),
    (277, 3, 1),
    (278, 4, 1),
    (279, 4, 2),
  ];
  for (var i = 0; i < tags.length; i++) {
    final at = 10 + i * 12;
    final (tag, type, value) = tags[i];
    out.setUint16(at, tag, Endian.little);
    out.setUint16(at + 2, type, Endian.little);
    out.setUint32(at + 4, 1, Endian.little);
    out.setUint32(at + 8, value, Endian.little);
  }
  out.setUint8(123, 255);
  return out.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTransientAccessFixture();
  const library = String.fromEnvironment('REELNEST_MPV_PATH');
  const heic = String.fromEnvironment('REELNEST_HEIC_FIXTURE');
  for (final fixture in [('bmp', _bmp()), ('tiff', _tiff())]) {
    test(
      'native custom ${fixture.$1} preserves dimensions and accepts black image',
      () async {
        MediaKit.ensureInitialized(libmpv: library);
        final root = await Directory.systemTemp.createTemp(
          'reelnest-custom-image-',
        );
        try {
          final file = await File(p.join(root.path, 'image.${fixture.$1}'))
              .writeAsBytes(fixture.$2);
          final bytes = await CustomArtworkImporter(temporary: () async => root)
              .read(file.path, VideoPreviewCancellation());
          final codec = await ui.instantiateImageCodec(bytes);
          final image = (await codec.getNextFrame()).image;
          expect((image.width, image.height), (2, 1));
          image.dispose();
          codec.dispose();
        } finally {
          await root.delete(recursive: true);
        }
      },
      skip: library.isEmpty,
    );
  }
  test('native HEIC custom image decodes with bundled runtime', () async {
    MediaKit.ensureInitialized(libmpv: library);
    final root = await Directory.systemTemp.createTemp('reelnest-custom-heic-');
    try {
      final bytes = await CustomArtworkImporter(temporary: () async => root)
          .read(heic, VideoPreviewCancellation());
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      expect(image.width, greaterThan(100));
      expect(image.height, greaterThan(100));
      image.dispose();
      codec.dispose();
    } finally {
      await root.delete(recursive: true);
    }
  }, skip: library.isEmpty || heic.isEmpty);
}
