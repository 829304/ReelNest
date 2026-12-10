import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../application/async_tasks.dart';
import '../../domain/ftp_location.dart';
import '../../domain/media_source.dart';
import '../../storage/runtime_storage_paths.dart';
import 'ftp_client.dart';

/// Stages the edit locally, verifies the upload, and publishes it with one
/// server rename. Replacement never deletes the destination first.
class FtpFileEditor {
  const FtpFileEditor({this.client = const FtpClient(), this.temporary});
  final FtpClient client;
  final Future<Directory> Function()? temporary;
  static final _writes = SerialTaskQueue();

  Future<T> edit<T>(
    FtpLocation file,
    FtpCredentials credentials, {
    required int maximumBytes,
    required bool mustExist,
    required ScanCancellation cancellation,
    required Future<void> Function() validate,
    required Future<({T result, bool publish})> Function(File local) prepare,
  }) => _writes.run(() async {
    cancellation.check();
    await validate();
    final root =
        await (temporary?.call() ?? RuntimeStoragePaths.current.temporary());
    final stage = await root.createTemp('ftp-edit-');
    final local = File(
      p.join(stage.path, 'media${p.posix.extension(file.name)}'),
    );
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final upload = file.parent.child(
      '.reelnest-ftp-upload-$token',
      directory: false,
    );
    var uploadStarted = false;
    try {
      final existing = await _entry(file, credentials, cancellation);
      if (existing == null && mustExist) {
        throw const SourceFailure('FTP 原文件已不存在，请重新扫描来源。');
      }
      Digest? original;
      if (existing != null) {
        _checkSize(existing.bytes, maximumBytes);
        final sink = local.openWrite();
        try {
          await sink.addStream(
            _read(file, credentials, existing.bytes, cancellation),
          );
        } finally {
          await sink.close();
        }
        original = await sha256.bind(local.openRead()).single;
      }
      final result = await prepare(local);
      if (!result.publish) return result.result;
      final size = await local.length();
      _checkSize(size, maximumBytes);
      final expected = await sha256.bind(local.openRead()).single;
      cancellation.check();
      await validate();
      uploadStarted = true;
      await client.upload(
        upload,
        credentials,
        local,
        cancellation: cancellation,
      );
      if (await _digest(upload, credentials, size, cancellation) != expected) {
        throw const SourceFailure('FTP 上传校验失败，原文件已保留。');
      }
      final latest = await _entry(file, credentials, cancellation);
      if (latest?.bytes != existing?.bytes ||
          (latest != null &&
              await _digest(file, credentials, latest.bytes, cancellation) !=
                  original)) {
        throw const SourceFailure('FTP 原文件在编辑期间已变化，已保留服务器文件。');
      }
      await validate();
      cancellation.check();
      // This is the commit point. Do not interrupt it on UI cancellation.
      await client.rename(upload, file, credentials);
      uploadStarted = false;
      return result.result;
    } finally {
      if (uploadStarted) {
        try {
          await client.deleteTemporary(upload, credentials);
        } catch (_) {
          // The server may have already renamed it, or refused cleanup.
        }
      }
      try {
        await stage.delete(recursive: true);
      } on FileSystemException {
        // A local antivirus can temporarily hold a staging file.
      }
    }
  });

  Future<FtpEntry?> _entry(
    FtpLocation file,
    FtpCredentials account,
    ScanCancellation token,
  ) async {
    final result = await client.stat(file, account, cancellation: token);
    if (result?.directory == true) throw const SourceFailure('FTP 写回目标是目录。');
    return result;
  }

  static void _checkSize(int bytes, int maximum) {
    if (bytes <= 0 || bytes > maximum) {
      throw const SourceFailure('FTP 文件大小超出本次写回范围。');
    }
  }

  Future<Digest> _digest(
    FtpLocation file,
    FtpCredentials account,
    int bytes,
    ScanCancellation token,
  ) => sha256.bind(_read(file, account, bytes, token)).single;

  Stream<List<int>> _read(
    FtpLocation file,
    FtpCredentials account,
    int bytes,
    ScanCancellation token,
  ) async* {
    var count = 0;
    await for (final block in client.read(
      file,
      account,
      timeout: const Duration(minutes: 10),
      cancellation: token,
    )) {
      count += block.length;
      if (count > bytes) throw const SourceFailure('FTP 文件在读取期间发生变化。');
      yield block;
    }
    if (count != bytes) throw const SourceFailure('FTP 文件传输不完整。');
  }
}
