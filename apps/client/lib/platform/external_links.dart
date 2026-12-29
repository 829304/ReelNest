import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'windows_shell.dart';

typedef ExternalLinkOpener = Future<void> Function(Uri uri);
final externalLinkOpenerProvider = Provider<ExternalLinkOpener>(
  (_) => openExternalLink,
);

Future<void> openExternalLink(Uri uri) async {
  if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    throw const FormatException('Invalid external link');
  }
  if (Platform.isIOS) {
    bool? opened;
    try {
      opened = await const MethodChannel('reelnest/external_links')
          .invokeMethod<bool>('open', uri.toString());
    } on MissingPluginException {
      throw const FileSystemException('无法打开浏览器');
    } on PlatformException {
      throw const FileSystemException('无法打开浏览器');
    }
    if (opened != true) throw const FileSystemException('无法打开浏览器');
    return;
  }
  await _openWithDesktop(uri.toString(), '无法打开浏览器');
}

Future<void> openLocalDirectory(Directory directory) async {
  await _openWithDesktop(await directory.resolveSymbolicLinks(), '无法打开目录');
}

Future<void> _openWithDesktop(String target, String failure) async {
  if (Platform.isWindows) {
    if (!await Isolate.run(() => shellOpenWindows(target))) {
      throw FileSystemException(failure);
    }
  } else {
    final process = await Process.start(
      Platform.isMacOS ? '/usr/bin/open' : 'xdg-open',
      [target],
      mode: ProcessStartMode.detached,
    );
    if (process.pid <= 0) throw FileSystemException(failure);
  }
}
