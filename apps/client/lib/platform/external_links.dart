import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:win32/win32.dart';

typedef ExternalLinkOpener = Future<void> Function(Uri uri);
final externalLinkOpenerProvider = Provider<ExternalLinkOpener>(
  (_) => openExternalLink,
);

Future<void> openExternalLink(Uri uri) async {
  if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('Invalid external link');
  }
  await _openWithDesktop(uri.toString(), '无法打开浏览器');
}

Future<void> openLocalDirectory(Directory directory) async {
  await _openWithDesktop(await directory.resolveSymbolicLinks(), '无法打开目录');
}

Future<void> _openWithDesktop(String target, String failure) async {
  if (Platform.isWindows) {
    final value = await Isolate.run(
      () => using(
        (arena) => ShellExecute(
          null,
          'open'.toPcwstr(allocator: arena),
          target.toPcwstr(allocator: arena),
          null,
          null,
          SW_SHOWNORMAL,
        ).address,
      ),
    );
    if (value <= 32) throw FileSystemException(failure);
  } else {
    final process = await Process.start(
      Platform.isMacOS ? '/usr/bin/open' : 'xdg-open',
      [target],
      mode: ProcessStartMode.detached,
    );
    if (process.pid <= 0) throw FileSystemException(failure);
  }
}
