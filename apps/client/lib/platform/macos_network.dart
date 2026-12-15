import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../domain/media_source.dart';
import '../domain/smb_location.dart';

class MacosNetworkShare {
  static const _channel = MethodChannel('reelnest/macos_network');
  static MacosNetworkShare? get current =>
      Platform.isMacOS ? MacosNetworkShare() : null;

  Future<String> mount(
    SmbLocation location, {
    String? username,
    String? password,
  }) async {
    final address = Uri(
      scheme: 'smb',
      host: location.host,
      pathSegments: [location.share],
    );
    if (username != null && username.trim().isEmpty) {
      throw const SourceFailure('请输入用户名。');
    }
    try {
      final root = await _channel.invokeMethod<String>('mount', {
        'address': address.toString(),
        'username': username,
        'password': password,
      });
      if (root != null && p.isAbsolute(root) && p.normalize(root) != '/') {
        final initial = p.joinAll([root, ...location.folders]);
        return location.folders.isEmpty ? root : await validate(root, initial);
      }
    } on PlatformException {
      throw const SourceFailure('无法挂载 SMB 共享，请检查地址、网络和登录权限。');
    }
    throw const SourceFailure('未找到已挂载的 SMB 共享。');
  }

  Future<String> validate(String initial, String selection) async {
    final root = await Directory(initial).resolveSymbolicLinks();
    final selected = await Directory(selection).resolveSymbolicLinks();
    if (!p.equals(root, selected) && !p.isWithin(root, selected)) {
      throw const SourceFailure('请选择刚刚挂载的 SMB 共享内的目录。');
    }
    return selected;
  }
}
