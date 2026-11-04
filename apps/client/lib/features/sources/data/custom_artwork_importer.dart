import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../platform/transient_file_access.dart';
import '../../../player/mpv_video_frame_preview.dart';
import '../../../storage/runtime_storage_paths.dart';
import '../../playback/domain/video_frame_preview.dart';

/// Own a bounded snapshot before decoding, so removing the selected file later
/// cannot break saved artwork. Native fallback has file-only protocol access.
class CustomArtworkImporter {
  CustomArtworkImporter({Future<Directory> Function()? temporary})
    : temporary = temporary ?? _temporaryDirectory;
  final Future<Directory> Function() temporary;
  static Future<Directory> _temporaryDirectory() async {
    final paths = RuntimeStoragePaths.current;
    final directory = await paths.temporary();
    if (await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      await directory.create(recursive: true);
    }
    final canonical = await directory.resolveSymbolicLinks();
    if (paths.portable &&
        !p.isWithin(await paths.root.resolveSymbolicLinks(), canonical)) {
      throw const SourceFailure('封面临时目录位于程序目录之外，请检查便携存储目录。');
    }
    return Directory(canonical);
  }

  static const maxBytes = 32 * 1024 * 1024;
  static const extensions = [
    'jpg',
    'jpeg',
    'png',
    'heic',
    'tif',
    'tiff',
    'webp',
    'bmp',
  ];

  Future<Uint8List> read(String path, VideoPreviewCancellation token) async {
    TransientFileAccess? access;
    Directory? staging;
    try {
      if (token.isCancelled) throw const SourceFailure('封面操作已取消。');
      access = await TransientFileAccess.acquire(path);
      final file = File(path);
      if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
        throw const SourceFailure('请选择有效的封面图片文件。');
      }
      final builder = BytesBuilder(copy: false);
      await for (final part in file.openRead()) {
        if (token.isCancelled) throw const SourceFailure('封面操作已取消。');
        if (builder.length + part.length > maxBytes) {
          throw const SourceFailure('封面图片过大，请选择不超过 32 MB 的图片。');
        }
        builder.add(part);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) throw const SourceFailure('封面图片为空或无法读取。');
      final png =
          bytes.length >= 8 &&
          bytes[0] == 137 &&
          bytes[1] == 80 &&
          bytes[2] == 78 &&
          bytes[3] == 71;
      final jpeg =
          bytes.length >= 3 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255;
      final webp =
          bytes.length >= 12 &&
          String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
      if (png || jpeg || webp) {
        return bytes; // Store validates decoder/dimensions.
      }
      final bmp = bytes.length >= 2 && bytes[0] == 66 && bytes[1] == 77;
      final tiff =
          bytes.length >= 4 &&
          ((bytes[0] == 73 &&
                  bytes[1] == 73 &&
                  bytes[2] == 42 &&
                  bytes[3] == 0) ||
              (bytes[0] == 77 &&
                  bytes[1] == 77 &&
                  bytes[2] == 0 &&
                  bytes[3] == 42));
      final heic =
          bytes.length >= 16 &&
          String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp' &&
          [
            'heic',
            'heix',
            'hevc',
            'hevx',
            'mif1',
            'msf1',
          ].contains(String.fromCharCodes(bytes.sublist(8, 12)));
      if (!bmp && !tiff && !heic) {
        throw const SourceFailure(
          '封面图片格式无效，请选择 JPEG、PNG、HEIC、TIFF、WebP 或 BMP 图片。',
        );
      }
      if (token.isCancelled) throw const SourceFailure('封面操作已取消。');
      staging = await (await temporary()).createTemp('url-artwork-');
      final snapshot = File(
        '${staging.path}/image.${bmp
            ? 'bmp'
            : tiff
            ? 'tiff'
            : 'heic'}',
      );
      await snapshot.writeAsBytes(bytes, flush: true);
      final result = await generateMpvVideoPreview(
        VideoPreviewResource(
          identity: (sourceId: 'artwork', localId: 'selected'),
          location: snapshot.path,
        ),
        Duration.zero,
        token,
        artworkImage: true,
      );
      if (result == null) throw const SourceFailure('无法解码所选封面图片，请检查图片文件。');
      return result;
    } on SourceFailure {
      rethrow;
    } catch (_) {
      throw const SourceFailure('封面导入失败，请检查文件读取权限和存储空间。');
    } finally {
      try {
        if (staging != null) await staging.delete(recursive: true);
      } catch (_) {
        /* Only this operation's owned scratch directory remains. */
      }
      try {
        await access?.release();
      } catch (_) {
        /* Do not expose native paths. */
      }
    }
  }
}
