import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../../../domain/ftp_location.dart';
import '../../../domain/media_source.dart';
import '../../../sources/ftp/ftp_client.dart';
import '../../../storage/runtime_storage_paths.dart';
import 'music_tags.dart';

class FtpMusicTags {
  const FtpMusicTags(this.client, {this.temporary});
  final FtpClient client;
  final Future<Directory> Function()? temporary;

  Future<MusicTags?> read(
    FtpLocation file,
    FtpCredentials account,
    int bytes,
    ScanCancellation token,
  ) => _withPrefix(file, account, bytes, token, (path, complete) async {
    return (await readMusicTags([path], includeDuration: complete)).single;
  });

  Future<String?> embeddedLyrics(
    FtpLocation file,
    FtpCredentials account,
    int bytes,
    ScanCancellation token,
  ) => _withPrefix(
    file,
    account,
    bytes,
    token,
    (path, _) => readEmbeddedMusicLyrics(path),
  );

  Future<String?> sidecarLyrics(
    FtpLocation file,
    FtpCredentials account,
    ScanCancellation token,
  ) async {
    final entries = await client.list(
      file.parent,
      account,
      cancellation: token,
    );
    for (final extension in ['.lrc', '.txt']) {
      final name = p.posix.setExtension(file.name, extension);
      final entry = entries
          .where((row) => !row.directory && row.name == name)
          .firstOrNull;
      if (entry == null || entry.bytes <= 0 || entry.bytes > 1024 * 1024) {
        continue;
      }
      final buffer = <int>[];
      final lyrics = file.parent.child(entry.name, directory: false);
      await for (final block in client.read(
        lyrics,
        account,
        offset: 0,
        end: entry.bytes - 1,
        timeout: const Duration(seconds: 25),
        cancellation: token,
      )) {
        if (buffer.length + block.length > entry.bytes) {
          throw const SourceFailure('FTP 歌词超出预期长度。');
        }
        buffer.addAll(block);
      }
      try {
        if (buffer.length == entry.bytes) {
          final value = utf8.decode(buffer).trim();
          if (value.isNotEmpty) return value;
        }
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Future<T?> _withPrefix<T>(
    FtpLocation file,
    FtpCredentials account,
    int bytes,
    ScanCancellation token,
    Future<T?> Function(String path, bool complete) read,
  ) async {
    if (bytes <= 0) return null;
    const limit = 1024 * 1024;
    final length = min(bytes, limit);
    final root =
        await (temporary?.call() ?? RuntimeStoragePaths.current.temporary());
    final stage = await root.createTemp('ftp-tags-');
    final local = File(
      p.join(stage.path, 'track${p.posix.extension(file.name)}'),
    );
    try {
      var written = 0;
      final sink = local.openWrite();
      try {
        await for (final block in client.read(
          file,
          account,
          offset: 0,
          end: length - 1,
          timeout: const Duration(seconds: 25),
          cancellation: token,
        )) {
          written += block.length;
          if (written > length) throw const SourceFailure('FTP 标签探测超出预期长度。');
          sink.add(block);
        }
      } finally {
        await sink.close();
      }
      token.check();
      return written == length ? await read(local.path, bytes == length) : null;
    } finally {
      if (await local.exists()) await local.delete();
      await stage.delete();
    }
  }
}
