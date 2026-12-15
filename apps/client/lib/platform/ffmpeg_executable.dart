import 'dart:io';

import 'package:path/path.dart' as p;

/// Locate the bundled or system executable without searching relative PATH entries.
Future<String?> findFfmpegExecutable({String? executable}) async {
  final name = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  final base = p.dirname(Platform.resolvedExecutable);
  final searchPath = Platform.environment['PATH'] ?? '';
  final locations = executable != null
      ? [executable]
      : [
          p.join(base, 'data', 'tools', name),
          p.join(base, name),
          if (Platform.isMacOS) ...[
            p.join(base, '..', 'Resources', 'tools', name),
            '/opt/homebrew/bin/ffmpeg',
            '/usr/local/bin/ffmpeg',
            '/usr/bin/ffmpeg',
          ],
          for (final entry in searchPath.split(Platform.isWindows ? ';' : ':'))
            if (p.isAbsolute(entry)) p.join(entry, name),
        ];
  for (final candidate in locations) {
    if (!p.isAbsolute(candidate)) continue;
    final info = await File(candidate).stat();
    if (info.type == FileSystemEntityType.file &&
        (Platform.isWindows || info.mode & 0x49 != 0)) {
      return candidate;
    }
  }
  return null;
}
