import 'media_source.dart';

class FtpLocation {
  FtpLocation._(this.server, Iterable<String> segments, this.directory)
    : segments = List.unmodifiable(segments);

  final Uri server;
  final List<String> segments;
  final bool directory;
  bool get secure => server.scheme == 'ftps';
  String get name => segments.last;
  String get commandPath => segments.join('/');
  FtpLocation get parent =>
      FtpLocation._(server, segments.take(segments.length - 1), true);
  bool get explicitTls => secure && server.hasPort && server.port == 21;
  Uri get uri => _url(server);
  Uri get transferUri =>
      explicitTls ? _url(Uri(scheme: 'ftp', host: server.host, port: 21)) : uri;

  Uri _url(Uri base) => segments.isEmpty
      ? base.replace(path: '/')
      : base.replace(pathSegments: [...segments, if (directory) '']);

  static const _invalid = SourceFailure('请输入有效的 FTP 或 FTPS 目录地址。');

  factory FtpLocation.parse(String value) {
    try {
      final uri = Uri.parse(value.trim());
      if ((uri.scheme != 'ftp' && uri.scheme != 'ftps') ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          uri.authority.contains('@') ||
          uri.hasQuery ||
          uri.hasFragment ||
          (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
        throw _invalid;
      }
      final parts = uri.pathSegments.toList();
      if (parts.lastOrNull == '') parts.removeLast();
      if (!parts.every(validName)) throw _invalid;
      return FtpLocation._(
        Uri(
          scheme: uri.scheme,
          host: uri.host,
          port: uri.hasPort ? uri.port : null,
        ),
        parts,
        true,
      );
    } on FormatException {
      throw _invalid;
    }
  }

  static final _controlOrSeparator = RegExp(r'[/\\\x00-\x1f\x7f]');
  static bool validName(String value) =>
      value.isNotEmpty &&
      value != '.' &&
      value != '..' &&
      !_controlOrSeparator.hasMatch(value);

  FtpLocation child(String name, {required bool directory}) {
    if (!this.directory || !validName(name)) throw _invalid;
    return FtpLocation._(server, [...segments, name], directory);
  }

  FtpLocation file(String relativeId) {
    final parts = relativeId.split('/');
    if (!directory || !parts.every(validName)) throw _invalid;
    return FtpLocation._(server, [...segments, ...parts], false);
  }
}
