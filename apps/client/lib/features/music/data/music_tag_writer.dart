import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../platform/atomic_nfo_publish.dart';

class MusicFileTagWriteResult {
  const MusicFileTagWriteResult({required this.didWriteFile, this.warning});

  final bool didWriteFile;
  final String? warning;
}

class MusicTagWriter {
  MusicTagWriter({
    this.executable,
    this.timeout = const Duration(seconds: 90),
    this.beforeCommit,
    this.publish = publishAtomicFile,
  });

  final String? executable;
  final Duration timeout;
  final Future<void> Function()? beforeCommit;
  final Future<bool> Function(String, String, String?) publish;

  static const _extensions = {
    '.aac',
    '.aif',
    '.aiff',
    '.flac',
    '.m4a',
    '.mp3',
    '.ogg',
    '.opus',
    '.wav',
    '.wv',
  };
  static const _artworkExtensions = {'.flac', '.m4a', '.mp3', '.ogg', '.opus'};
  static const _maximumMetadata = 8 * 1024 * 1024;
  static const _maximumArtwork = 32 * 1024 * 1024;
  static final _active = <String>{};

  static bool supportsPath(String path) =>
      p.isAbsolute(path) && supportsFormat(path);

  static bool supportsFormat(String path) =>
      _extensions.contains(p.extension(path).toLowerCase());

  Future<bool> available() async => await _findExecutable() != null;

  Future<String?> _findExecutable() async {
    final name = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final base = p.dirname(Platform.resolvedExecutable);
    final searchPath = Platform.environment['PATH'] ?? '';
    final locations = executable != null
        ? [executable!]
        : [
            p.join(base, 'data', 'tools', name),
            p.join(base, name),
            if (Platform.isMacOS) ...[
              p.join(base, '..', 'Resources', 'tools', name),
              '/opt/homebrew/bin/ffmpeg',
              '/usr/local/bin/ffmpeg',
              '/usr/bin/ffmpeg',
            ],
            for (final entry in searchPath.split(
              Platform.isWindows ? ';' : ':',
            ))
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

  Future<MusicFileTagWriteResult> write(
    String path,
    Map<String, Object?> tags, {
    String? artworkPath,
    ScanCancellation? cancellation,
    Future<void> Function()? validate,
  }) async {
    if (!supportsPath(path)) {
      throw const SourceFailure('仅支持对指定格式的本地音频文件写入标签。');
    }
    final target = p.normalize(path);
    final key = Platform.isWindows ? target.toLowerCase() : target;
    if (!_active.add(key)) {
      throw const SourceFailure('该音频文件正在写入标签，请稍后重试。');
    }
    try {
      return await _write(target, tags, artworkPath, cancellation, validate);
    } on FileSystemException {
      throw const SourceFailure('无法访问音频文件或临时目录，请检查文件是否被占用及目录权限。');
    } finally {
      _active.remove(key);
    }
  }

  Future<MusicFileTagWriteResult> _write(
    String target,
    Map<String, Object?> tags,
    String? artworkPath,
    ScanCancellation? token,
    Future<void> Function()? validate,
  ) async {
    token?.check();
    await validate?.call();
    await _checkTarget(target);
    final origin = File(target);
    final originalStat = await origin.stat();
    if (originalStat.mode & 0x92 == 0) {
      throw const SourceFailure('音频文件不可写，请检查文件权限。');
    }

    final extension = p.extension(target).toLowerCase();
    final fields = _writableFields(tags);
    final warnings = <String>[];
    if (artworkPath != null) {
      if (!_artworkExtensions.contains(extension)) {
        warnings.add('此音频格式不支持写入封面。');
        artworkPath = null;
      } else if (!p.isAbsolute(artworkPath) ||
          !await _validArtwork(File(artworkPath))) {
        warnings.add('封面文件不可用，无法嵌入音频。');
        artworkPath = null;
      }
    }
    if (fields.isEmpty && artworkPath == null) {
      return MusicFileTagWriteResult(
        didWriteFile: false,
        warning: [...warnings, '没有可写入的音频标签。'].join(' '),
      );
    }

    final executable = await _findExecutable();
    if (executable == null) {
      throw const SourceFailure('缺少 FFmpeg 音频标签组件，无法写回音频文件。');
    }
    final original = await _digest(origin, token);
    final parent = Directory(p.dirname(target));
    final workspace = await parent.createTemp('.reelnest-tagging-');
    final temporary = File(p.join(workspace.path, 'output$extension'));
    final metadata = File(p.join(workspace.path, 'tags.ffmeta'));
    final cover = File(p.join(workspace.path, 'cover.png'));
    final previousCover = File(p.join(workspace.path, 'previous-cover.png'));
    final suffix = p.basename(workspace.path).split('-').last;
    final backup = File(
      p.join(parent.path, '.reelnest-tag-backup-$suffix$extension'),
    );
    try {
      final vorbis = _usesVorbisComments(extension);
      var embedded =
          artworkPath != null &&
          await _prepareCover(executable, artworkPath, cover, token);
      if (artworkPath != null && !embedded) {
        warnings.add('封面写入失败，已尝试只写入文字标签。');
      }
      if (!embedded && fields.isEmpty) {
        return MusicFileTagWriteResult(
          didWriteFile: false,
          warning: warnings.join(' '),
        );
      }
      String? picture = vorbis
          ? (embedded
                ? await _vorbisPicture(cover)
                : await _existingVorbisPicture(
                    executable,
                    target,
                    previousCover,
                    token,
                  ))
          : null;
      await _writeMetadata(metadata, fields, picture: picture);
      var remuxed = await _render(
        executable,
        target,
        temporary.path,
        metadata.path,
        embedded && !vorbis ? cover.path : null,
        extension,
        token,
      );
      if (!remuxed && embedded) {
        await _delete(temporary);
        if (vorbis) {
          picture = await _existingVorbisPicture(
            executable,
            target,
            previousCover,
            token,
          );
          await _writeMetadata(metadata, fields, picture: picture);
        }
        remuxed =
            fields.isNotEmpty &&
            await _render(
              executable,
              target,
              temporary.path,
              metadata.path,
              null,
              extension,
              token,
            );
        embedded = false;
        if (remuxed) warnings.add('封面写入失败，已尝试只写入文字标签。');
      }
      if (!remuxed) {
        throw const SourceFailure('FFmpeg 无法写入当前音频文件，原文件已保留。');
      }
      if (!await temporary.exists() || await temporary.length() == 0) {
        throw const SourceFailure('标签输出为空，原文件已保留。');
      }
      final originalAudio = await _audioFingerprint(executable, target, token);
      final stagedAudio = await _audioFingerprint(
        executable,
        temporary.path,
        token,
      );
      if (stagedAudio != originalAudio) {
        throw const SourceFailure('标签写回改变了音轨数据，原文件已保留。');
      }
      if ((embedded || picture != null) &&
          !await _hasAttachedCover(executable, temporary.path, token)) {
        throw const SourceFailure('标签输出未通过封面校验，原文件已保留。');
      }
      final missing = await _missingFields(
        executable,
        temporary.path,
        fields,
        extension,
        token,
      );
      if (missing.isNotEmpty) {
        warnings.add('此音频容器未保留以下标签：${missing.join('、')}。');
      }
      if (!embedded && missing.length == fields.length) {
        return MusicFileTagWriteResult(
          didWriteFile: false,
          warning: warnings.join(' '),
        );
      }

      await temporary.setLastModified(originalStat.modified);
      final written = await _digest(temporary, token);
      await beforeCommit?.call();
      token?.check();
      await validate?.call();
      await _checkTarget(target);
      if (await _digest(origin, token) != original) {
        throw const SourceFailure('音频文件在写入期间被其他程序修改，已保留外部修改。');
      }
      if (await FileSystemEntity.type(backup.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const SourceFailure('写入安全副本的位置已被占用，原文件已保留。');
      }
      token?.check();
      return await _publish(
        origin,
        temporary,
        backup,
        workspace,
        original,
        written,
        warnings,
      );
    } finally {
      await _delete(temporary);
      await _delete(metadata);
      await _delete(cover);
      await _delete(previousCover);
      try {
        await workspace.delete();
      } on FileSystemException {
        // Never recursively remove unexpected files in the media directory.
      }
    }
  }

  Future<MusicFileTagWriteResult> _publish(
    File origin,
    File temporary,
    File backup,
    Directory workspace,
    Digest original,
    Digest written,
    List<String> warnings,
  ) async {
    try {
      await publish(temporary.path, origin.path, backup.path);
    } on Object {
      // Native replacement can fail partway; inspect the actual files below.
    }
    final actual = await _digestIfFile(origin);
    final saved = await _digestIfFile(backup);
    if (actual == written) {
      if (saved != original) {
        warnings.add('无法确认替换时的文件状态，安全副本已保留（如有）。');
      } else if (!await _delete(backup)) {
        warnings.add('标签已写入，临时安全副本仍保留。');
      }
      return MusicFileTagWriteResult(
        didWriteFile: true,
        warning: warnings.isEmpty ? null : warnings.join(' '),
      );
    }
    if (actual == original) {
      if (saved == original) await _delete(backup);
      throw const SourceFailure('音频原子替换失败，原文件已保留。');
    }
    if (actual == null && saved == original) {
      final recovery = File(
        p.join(workspace.path, 'restore${p.extension(origin.path)}'),
      );
      try {
        await backup.copy(recovery.path);
        if (await _digest(recovery, null) == original) {
          await publish(recovery.path, origin.path, null);
        }
      } on Object {
        // Recheck the destination before removing the only safety copy.
      } finally {
        await _delete(recovery);
      }
      if (await _digestIfFile(origin) == original) {
        await _delete(backup);
        throw const SourceFailure('音频原子替换失败，原文件已恢复。');
      }
    }
    throw SourceFailure('音频替换未完成，请检查原文件及安全副本 ${p.basename(backup.path)}。');
  }

  static Map<String, String> _writableFields(Map<String, Object?> tags) {
    final values = <String, String>{};
    for (final key in ['title', 'artist', 'album', 'genre', 'lyrics']) {
      final value = tags[key];
      if (value is String && value.trim().isNotEmpty) {
        values[key] = value
            .trim()
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n');
      }
    }
    final track = tags['trackNumber'];
    if (track is int && track > 0) values['track'] = '$track';
    final year = tags['year'];
    if (year is int && year > 0) values['date'] = '$year';
    if (utf8.encode(values.values.join()).length > _maximumMetadata ||
        values.values.any((value) => value.contains('\u0000'))) {
      throw const SourceFailure('待写入的音乐标签过长或包含不支持的字符。');
    }
    return values;
  }

  static String _escape(String value) => value.replaceAllMapped(
    RegExp(r'[\\=;#\n]'),
    (match) => '\\${match.group(0)}',
  );

  static Future<bool> _validArtwork(File file) async {
    final info = await file.stat();
    return info.type == FileSystemEntityType.file &&
        info.size > 0 &&
        info.size <= _maximumArtwork;
  }

  static Future<void> _checkTarget(String path) async {
    final file = File(path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const SourceFailure('找不到普通音频文件，符号链接不能用于文件标签写回。');
    }
    if (!p.equals(p.normalize(await file.resolveSymbolicLinks()), path)) {
      throw const SourceFailure('音频文件或父目录指向其他位置，已拒绝写回。');
    }
  }

  static Future<Digest> _digest(File file, ScanCancellation? token) => sha256
      .bind(
        file.openRead().map((bytes) {
          token?.check();
          return bytes;
        }),
      )
      .single;

  static Future<Digest?> _digestIfFile(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    return _digest(file, null);
  }

  static Future<bool> _delete(File file) async {
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
          FileSystemEntityType.file) {
        await file.delete();
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static bool _usesVorbisComments(String extension) =>
      extension == '.ogg' || extension == '.opus';

  static Future<void> _writeMetadata(
    File file,
    Map<String, String> fields, {
    String? picture,
  }) async {
    final document = StringBuffer(';FFMETADATA1\n');
    for (final field in fields.entries) {
      document.writeln('${field.key}=${_escape(field.value)}');
    }
    if (picture != null) {
      document.writeln('METADATA_BLOCK_PICTURE=${_escape(picture)}');
    }
    await file.writeAsString(document.toString(), flush: true);
  }

  // Xiph stores a base64-encoded FLAC picture metadata block in the
  // comments, so the Ogg/Opus muxer only receives valid media streams.
  static Future<String> _vorbisPicture(File cover) async {
    final image = await cover.readAsBytes();
    final mime = ascii.encode('image/png');
    final header = ByteData(32 + mime.length)
      ..setUint32(0, 3) // Front cover
      ..setUint32(4, mime.length)
      ..setUint32(28 + mime.length, image.length);
    final bytes = header.buffer.asUint8List()..setAll(8, mime);
    final block = Uint8List(bytes.length + image.length)
      ..setAll(0, bytes)
      ..setAll(bytes.length, image);
    return base64Encode(block);
  }

  Future<String?> _existingVorbisPicture(
    String executable,
    String source,
    File cover,
    ScanCancellation? token,
  ) async {
    if (!await _hasAttachedCover(executable, source, token)) return null;
    if (!await _prepareCover(
      executable,
      source,
      cover,
      token,
      attachedOnly: true,
    )) {
      throw const SourceFailure('无法在写回时保留已有封面，原文件已保留。');
    }
    return _vorbisPicture(cover);
  }

  Future<bool> _hasAttachedCover(
    String executable,
    String source,
    ScanCancellation? token,
  ) async => (await _run(executable, [
    '-protocol_whitelist',
    'file,pipe',
    '-i',
    source,
    '-map',
    '0:v:disp:attached_pic',
    '-frames:v',
    '1',
    '-c',
    'copy',
    '-f',
    'null',
    '-',
  ], token)).succeeded;

  Future<bool> _prepareCover(
    String executable,
    String source,
    File cover,
    ScanCancellation? token, {
    bool attachedOnly = false,
  }) async {
    // Limit frames in a separate command. Applying -frames:v to the remux
    // would stop the whole output before the audio streams are copied.
    final result = await _run(executable, [
      '-protocol_whitelist',
      'file,pipe',
      '-max_pixels',
      '33554432',
      '-i',
      source,
      '-map',
      attachedOnly ? '0:v:disp:attached_pic' : '0:v:0',
      '-frames:v',
      '1',
      '-c:v',
      'png',
      '-f',
      'image2',
      '-update',
      '1',
      cover.path,
    ], token);
    return result.succeeded && await _validArtwork(cover);
  }

  Future<String> _audioFingerprint(
    String executable,
    String path,
    ScanCancellation? token,
  ) async {
    final result = await _run(
      executable,
      [
        '-protocol_whitelist',
        'file,pipe',
        '-i',
        path,
        '-map',
        '0:a',
        '-c',
        'copy',
        '-f',
        'streamhash',
        '-hash',
        'sha256',
        'pipe:1',
      ],
      token,
      capture: true,
    );
    final hashes = ascii
        .decode(result.output, allowInvalid: true)
        .trim()
        .replaceAll('\r', '');
    final emptyHash = sha256.convert(const <int>[]).toString();
    if (!result.succeeded || hashes.isEmpty || hashes.contains(emptyHash)) {
      throw const SourceFailure('标签输出未通过完整音轨校验，原文件已保留。');
    }
    return hashes;
  }

  Future<bool> _render(
    String executable,
    String input,
    String output,
    String metadata,
    String? cover,
    String extension,
    ScanCancellation? token,
  ) async {
    final pictureMetadata = _usesVorbisComments(extension);
    return (await _run(executable, [
      '-n',
      '-protocol_whitelist',
      'file,pipe',
      '-i',
      input,
      '-f',
      'ffmetadata',
      '-i',
      metadata,
      if (cover != null) ...[
        '-protocol_whitelist',
        'file,pipe',
        '-max_pixels',
        '33554432',
        '-i',
        cover,
      ],
      '-map',
      '0:a',
      if (cover != null) ...['-map', '2:v:0'],
      '-map',
      cover != null || pictureMetadata ? '0:V?' : '0:v?',
      '-map',
      '0:s?',
      '-map',
      '0:d?',
      '-map',
      '0:t?',
      '-c',
      'copy',
      '-map_metadata',
      '1:g',
      '-map_metadata',
      '0:g',
      if (pictureMetadata) ...[
        '-map_metadata:s:a',
        '1:g',
        '-map_metadata:s:a',
        '0:s:a:0',
      ],
      if (cover != null) ...[
        '-disposition:v:0',
        'attached_pic',
        '-metadata:s:v:0',
        'title=Album cover',
        '-metadata:s:v:0',
        'comment=Cover (front)',
      ],
      if (extension == '.mp3') ...['-id3v2_version', '3', '-write_id3v1', '1'],
      if (extension == '.aac' ||
          extension == '.aif' ||
          extension == '.aiff') ...[
        '-write_id3v2',
        '1',
      ],
      output,
    ], token)).succeeded;
  }

  Future<List<String>> _missingFields(
    String executable,
    String path,
    Map<String, String> fields,
    String extension,
    ScanCancellation? token,
  ) async {
    if (fields.isEmpty) return const [];
    final streamMetadata = _usesVorbisComments(extension);
    final result = await _run(
      executable,
      [
        '-protocol_whitelist',
        'file,pipe',
        '-i',
        path,
        '-map_metadata',
        streamMetadata ? '0:s:a:0' : '0:g',
        '-f',
        'ffmetadata',
        'pipe:1',
      ],
      token,
      capture: true,
    );
    if (!result.succeeded) {
      throw const SourceFailure('无法读取写入后的音乐标签，原文件已保留。');
    }
    final actual = <String, String>{};
    final document = utf8.decode(result.output, allowMalformed: true);
    for (final match in RegExp(
      r'((?:\\[\s\S]|[^\n=\\])*)=((?:\\[\s\S]|[^\n\\])*)',
    ).allMatches(document)) {
      final key = match.group(1)!.toLowerCase();
      actual[key] = match
          .group(2)!
          .replaceAllMapped(RegExp(r'\\([\s\S])'), (match) => match.group(1)!);
    }
    const labels = {
      'title': '歌名',
      'artist': '艺术家',
      'album': '专辑',
      'genre': '风格',
      'lyrics': '歌词',
      'track': '曲号',
      'date': '年份',
    };
    return [
      for (final field in fields.entries)
        if (actual[field.key] != field.value &&
            !(field.key == 'track' && actual['tracknumber'] == field.value) &&
            !(field.key == 'date' && actual['year'] == field.value))
          labels[field.key]!,
    ];
  }

  Future<({bool succeeded, List<int> output})> _run(
    String executable,
    List<String> args,
    ScanCancellation? token, {
    bool capture = false,
  }) async {
    token?.check();
    final Process process;
    try {
      process = await Process.start(executable, [
        '-hide_banner',
        '-loglevel',
        'error',
        '-nostdin',
        ...args,
      ]);
    } on ProcessException {
      throw const SourceFailure('无法启动 FFmpeg 音频标签组件。');
    }
    final output = <int>[];
    var exceeded = false;
    final exited = process.exitCode;
    final pipes = Future.wait<void>([
      process.stdout.forEach((bytes) {
        if (!capture || exceeded) return;
        if (output.length + bytes.length <= _maximumMetadata) {
          output.addAll(bytes);
        } else {
          exceeded = true;
          process.kill(ProcessSignal.sigkill);
        }
      }),
      process.stderr.drain<void>(),
    ]);
    unawaited(process.stdin.close());
    final finished = Future.wait<Object?>([exited, pipes]);
    void stop() => process.kill(ProcessSignal.sigkill);
    void Function()? unlisten;
    try {
      unlisten = token?.listen(stop);
      final value = await finished.timeout(timeout);
      token?.check();
      return (succeeded: !exceeded && value.first == 0, output: output);
    } on TimeoutException {
      stop();
      await _waitForTermination(finished);
      throw const SourceFailure('FFmpeg 音频标签写入或校验超时，原文件已保留。');
    } on ScanCancelled {
      stop();
      await _waitForTermination(finished);
      rethrow;
    } finally {
      unlisten?.call();
    }
  }

  Future<void> _waitForTermination(Future<List<Object?>> finished) async {
    try {
      await finished.timeout(const Duration(seconds: 5));
    } on Object {
      // Bounded wait even if a child fails to close its inherited handles.
    }
  }
}
