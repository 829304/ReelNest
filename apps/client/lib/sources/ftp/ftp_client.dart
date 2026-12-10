import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../domain/ftp_location.dart';
import '../../domain/media_source.dart';

class FtpCredentials {
  FtpCredentials({String? username, this.password})
    : username = username?.trim() {
    final name = this.username;
    if ((name != null &&
            (name.isEmpty || name.contains(':') || _unsafe.hasMatch(name))) ||
        (password != null && (name == null || _unsafe.hasMatch(password!)))) {
      throw const SourceFailure('请输入有效的 FTP 登录名和密码。');
    }
  }

  final String? username, password;
  static final _unsafe = RegExp(r'[\x00-\x1f\x7f]');
  String encode() => jsonEncode({'username': username, 'password': password});
  factory FtpCredentials.decode(String value) {
    final data = jsonDecode(value) as Map<String, dynamic>;
    return FtpCredentials(
      username: data['username'] as String?,
      password: data['password'] as String?,
    );
  }

  String get curlConfig {
    if (username == null) return '';
    final secret = password ?? '';
    final credential = '$username:$secret'
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    return 'user = "$credential"\n';
  }
}

typedef FtpEntry = ({
  String name,
  bool directory,
  int bytes,
  DateTime modified,
});

class FtpClient {
  const FtpClient({this.executable, this.certificateAuthorityFile});
  final String? executable;
  final String? certificateAuthorityFile;
  static const _listingLimit = 8 * 1024 * 1024;

  Future<List<FtpEntry>> list(
    FtpLocation location,
    FtpCredentials credentials, {
    ScanCancellation? cancellation,
  }) async {
    final content = BytesBuilder(copy: false);
    await for (final block in _transfer(
      location,
      credentials,
      ['--request', 'MLSD'],
      timeout: const Duration(seconds: 25),
      cancellation: cancellation,
    )) {
      if (content.length + block.length > _listingLimit) {
        throw const SourceFailure('FTP 目录清单过大，请选更小的目录。');
      }
      content.add(block);
    }
    try {
      return parseDirectory(utf8.decode(content.takeBytes()));
    } on FormatException {
      throw const SourceFailure('FTP 目录不是有效的 UTF-8 清单，已有索引已保留。');
    }
  }

  Stream<List<int>> read(
    FtpLocation file,
    FtpCredentials credentials, {
    int? offset,
    int? end,
    Duration timeout = const Duration(hours: 6),
    ScanCancellation? cancellation,
  }) {
    final last = end?.toString() ?? '';
    return _transfer(
      file,
      credentials,
      [
        if (offset != null) ...['--range', '$offset-$last'],
      ],
      timeout: timeout,
      cancellation: cancellation,
    );
  }

  Future<FtpEntry?> stat(
    FtpLocation file,
    FtpCredentials credentials, {
    ScanCancellation? cancellation,
  }) async {
    final entries = await list(
      file.parent,
      credentials,
      cancellation: cancellation,
    );
    return entries.where((entry) => entry.name == file.name).firstOrNull;
  }

  Future<void> upload(
    FtpLocation file,
    FtpCredentials credentials,
    File input, {
    ScanCancellation? cancellation,
  }) => _transfer(
    file,
    credentials,
    ['--upload-file', input.path],
    timeout: const Duration(minutes: 10),
    cancellation: cancellation,
  ).drain<void>();

  Future<void> rename(
    FtpLocation from,
    FtpLocation to,
    FtpCredentials credentials, {
    ScanCancellation? cancellation,
  }) {
    if (from.directory || to.directory || from.parent.uri != to.parent.uri) {
      throw const SourceFailure('FTP 写回必须在同一个目录内提交。');
    }
    return _command(from.parent, credentials, [
      'RNFR ${from.commandPath}',
      'RNTO ${to.commandPath}',
    ], cancellation);
  }

  Future<void> deleteTemporary(FtpLocation file, FtpCredentials credentials) {
    if (!file.name.startsWith('.reelnest-ftp-upload-')) {
      throw const SourceFailure('无法删除非 ReelNest 临时文件。');
    }
    return _command(file.parent, credentials, [
      'DELE ${file.commandPath}',
    ], null);
  }

  Future<void> _command(
    FtpLocation folder,
    FtpCredentials credentials,
    List<String> commands,
    ScanCancellation? cancellation,
  ) => _transfer(
    folder,
    credentials,
    [
      '--head',
      for (final command in commands) ...['--quote', command],
    ],
    timeout: const Duration(seconds: 25),
    cancellation: cancellation,
  ).drain<void>();

  Stream<List<int>> _transfer(
    FtpLocation location,
    FtpCredentials credentials,
    List<String> options, {
    required Duration timeout,
    ScanCancellation? cancellation,
  }) async* {
    cancellation?.check();
    final root = Platform.environment['SystemRoot'];
    final binary =
        executable ??
        (Platform.isWindows && root != null && p.windows.isAbsolute(root)
            ? p.windows.join(root, 'System32', 'curl.exe')
            : null);
    if (binary == null) throw const SourceFailure('当前环境找不到 FTP 传输组件。');
    final Process process;
    try {
      process = await Process.start(binary, [
        '-q',
        '--silent',
        '--show-error',
        '--globoff',
        '--noproxy',
        '*',
        '--proto',
        '=ftp,ftps',
        '--ftp-skip-pasv-ip',
        '--connect-timeout',
        '8',
        '--max-time',
        timeout.inSeconds.toString(),
        if (location.secure) '--ssl-reqd',
        if (location.secure && certificateAuthorityFile != null) ...[
          '--cacert',
          certificateAuthorityFile!,
        ],
        '--config',
        '-',
        ...options,
        '--url',
        location.transferUri.toString(),
      ]);
    } on ProcessException {
      throw const SourceFailure('当前环境无法启动 FTP 传输组件。');
    }
    final removeListener = cancellation?.listen(() => process.kill());
    final errors = process.stderr.drain<void>().catchError((Object _) {});
    try {
      cancellation?.check();
      process.stdin.add(utf8.encode(credentials.curlConfig));
      await process.stdin.close();
      await for (final bytes in process.stdout) {
        cancellation?.check();
        yield bytes;
      }
      final status = await process.exitCode;
      cancellation?.check();
      if (status != 0) throw _failure(status);
    } finally {
      removeListener?.call();
      process.kill();
      await Future.wait<void>([process.exitCode.then((_) {}), errors])
          .timeout(const Duration(seconds: 3), onTimeout: () => []);
    }
  }

  static SourceFailure _failure(int status) => switch (status) {
    28 => const SourceFailure('FTP 请求超时，请检查连接后重试。'),
    9 || 67 => const SourceFailure('FTP 登录失败或目录访问受限。'),
    35 || 51 || 60 || 64 => const SourceFailure('FTPS 加密连接或证书校验失败。'),
    19 => const SourceFailure('服务器无法提供 FTP 目录清单（MLSD）。'),
    21 => const SourceFailure('FTP 服务器拒绝执行请求，原文件可能不允许覆盖。'),
    78 => const SourceFailure('FTP 文件或目录不存在。'),
    _ => SourceFailure('无法访问 FTP 服务器（错误 $status）。请检查地址和连接。'),
  };

  static List<FtpEntry> parseDirectory(String contents) {
    final entries = <FtpEntry>[];
    final names = <String>{};
    for (final line in const LineSplitter().convert(contents)) {
      if (line.isEmpty) continue;
      final separator = line.indexOf(' ');
      if (separator < 1) _invalidListing();
      final facts = <String, String>{};
      for (final pair in line.substring(0, separator).split(';')) {
        if (pair.isEmpty) continue;
        final equals = pair.indexOf('=');
        if (equals < 1) _invalidListing();
        facts[pair.substring(0, equals).toLowerCase()] = pair.substring(
          equals + 1,
        );
      }
      final type = facts['type']?.toLowerCase();
      if (type == null) _invalidListing();
      if (type != 'file' && type != 'dir') continue;
      final name = line.substring(separator + 1);
      if (!FtpLocation.validName(name) || !names.add(name)) _invalidListing();
      final bytes = facts['size'] == null ? null : int.tryParse(facts['size']!);
      if (type == 'file' && (bytes == null || bytes < 0)) _invalidListing();
      entries.add((
        name: name,
        directory: type == 'dir',
        bytes: bytes ?? 0,
        modified: _modified(facts['modify']),
      ));
    }
    return entries;
  }

  static Never _invalidListing() =>
      throw const SourceFailure('FTP 目录清单格式无效，已有索引已保留。');

  static final _mdtm = RegExp(
    r'^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)(?:\.\d+)?$',
  );
  static DateTime _modified(String? value) {
    final fields = _mdtm.firstMatch(value ?? '');
    if (fields == null) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return DateTime.utc(
      int.parse(fields[1]!),
      int.parse(fields[2]!),
      int.parse(fields[3]!),
      int.parse(fields[4]!),
      int.parse(fields[5]!),
      int.parse(fields[6]!),
    );
  }
}
