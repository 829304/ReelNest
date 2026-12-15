import 'package:path/path.dart' as p;

import 'media_source.dart';

/// A Windows filesystem path on an SMB share. Credentials are supplied
/// separately and never appear in stored source locations.
class SmbLocation {
  const SmbLocation._(this.host, this.share, this._folders);

  final String host, share;
  final List<String> _folders;

  List<String> get folders => List.unmodifiable(_folders);

  String get shareRoot => '\\\\$host\\$share';
  String get directory => [shareRoot, ..._folders].join(r'\');

  static final _authority = RegExp(r'^([a-zA-Z0-9_.-]+)(?::445)?$');
  static final _invalidPathCharacter = RegExp(r'[\x00-\x1f<>:"/\\|?*]');
  static const _invalidAddress = SourceFailure(
    '请输入包含共享名称的 SMB 地址，例如 smb://nas/Movies。',
  );

  factory SmbLocation.parse(String value) {
    final input = value.trim();
    if (input.startsWith(r'\\')) return SmbLocation.fromDirectory(input);
    if (RegExp(r'^ftps?://', caseSensitive: false).hasMatch(input)) {
      throw const SourceFailure('当前 Windows 版本仅支持连接 SMB 共享。');
    }
    final url = RegExp(
      r'^smb://([^/?#]+)/([^?#]+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (url == null) throw _invalidAddress;
    final authority = _authority.firstMatch(url[1]!);
    if (authority == null) throw _invalidAddress;
    try {
      return _create(
        authority[1]!,
        _withoutTrailingSeparators(
          url[2]!,
          '/',
        ).split('/').map(Uri.decodeComponent).toList(),
      );
    } on FormatException {
      throw _invalidAddress;
    }
  }

  factory SmbLocation.fromDirectory(String value) {
    var path = value.replaceAll('/', r'\');
    if (path.toUpperCase().startsWith(r'\\?\UNC\')) {
      path = r'\\' + path.substring(8);
    }
    final parts = _withoutTrailingSeparators(path, r'\').split(r'\');
    if (parts.length < 4 || parts[0].isNotEmpty || parts[1].isNotEmpty) {
      throw _invalidAddress;
    }
    return _create(parts[2], parts.skip(3).toList());
  }

  static SmbLocation _create(String host, List<String> parts) {
    if (!_authority.hasMatch(host) ||
        host.contains(':') ||
        !RegExp(r'[a-zA-Z0-9]').hasMatch(host) ||
        parts.isEmpty ||
        parts.any(
          (part) =>
              part.isEmpty ||
              part.endsWith('.') ||
              part.endsWith(' ') ||
              _invalidPathCharacter.hasMatch(part),
        )) {
      throw _invalidAddress;
    }
    return SmbLocation._(
      host.toLowerCase(),
      parts.first,
      parts.skip(1).toList(),
    );
  }

  static String _withoutTrailingSeparators(String value, String separator) {
    var end = value.length;
    while (end > 0 && value[end - 1] == separator) {
      end--;
    }
    return value.substring(0, end);
  }

  bool contains(SmbLocation selected) =>
      p.windows.equals(shareRoot, selected.shareRoot) &&
      (p.windows.equals(directory, selected.directory) ||
          p.windows.isWithin(directory, selected.directory));

  bool sameDirectory(SmbLocation other) =>
      p.windows.equals(directory, other.directory);
}
