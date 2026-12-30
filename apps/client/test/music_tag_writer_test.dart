import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/data/music_tag_writer.dart';
import 'package:reelnest/platform/atomic_nfo_publish.dart';

import 'support/test_directories.dart';

const _ffmpeg = String.fromEnvironment('REELNEST_FFMPEG_PATH');
const _native = _ffmpeg == ''
    ? 'Set REELNEST_FFMPEG_PATH to a native binary'
    : false;

void main() {
  late Directory workspace;
  setUp(() async {
    workspace = await testTempRoot.createTemp('reelnest-audio-tags-');
  });
  tearDown(() async {
    // Only the isolated directory created by this test.
    await workspace.delete(recursive: true);
  });

  test('missing FFmpeg cannot modify an audio file', () async {
    final track = File(p.join(workspace.path, 'song.flac'));
    await track.writeAsBytes([1, 2, 3]);
    final writer = MusicTagWriter(
      executable: p.join(workspace.path, 'missing'),
    );
    expect(await writer.available(), isFalse);
    await expectLater(
      writer.write(track.path, {'title': 'new'}),
      throwsA(isA<SourceFailure>()),
    );
    expect(await track.readAsBytes(), [1, 2, 3]);
    expect(
      MusicTagWriter.supportsPath(p.join(workspace.path, 'test.MP3')),
      isTrue,
    );
    expect(
      MusicTagWriter.supportsPath('https://example.com/test.mp3'),
      isFalse,
    );
  });

  test(
    'writes FLAC tags and a cover without changing the audio packets',
    () async {
      final track = await _createTrack(workspace);
      final artwork = p.join(workspace.path, 'cover.png');
      await _run([
        '-f',
        'lavfi',
        '-i',
        'color=red:size=32x32',
        '-frames:v',
        '1',
        '-threads',
        '1',
        artwork,
      ]);
      final previous = await _audioFingerprint(track);
      final originalModified = await track.lastModified();
      final lyrics =
          '[00:01.00] 第一行 \\ #;=\n[00:02.00] ${List.filled(35000, 'a').join()}';
      final result = await MusicTagWriter(executable: _ffmpeg)
          .write(track.path, {
            'title': '新歌名',
            'artist': '新艺人',
            'album': '专辑',
            'year': 2026,
            'trackNumber': 3,
            'lyrics': lyrics,
          }, artworkPath: artwork);
      expect(result.didWriteFile, isTrue);
      expect(result.warning, isNull);
      final output = (await _run([
        '-i',
        track.path,
        '-map_metadata',
        '0',
        '-f',
        'ffmetadata',
        '-',
      ])).toLowerCase();
      expect(output, contains('title=新歌名'));
      expect(output, contains('artist=新艺人'));
      expect(output, contains('copyright=original rights'));
      expect(output, contains('lyrics=[00:01.00]'));
      expect(await _audioFingerprint(track), previous);
      await _run([
        '-i',
        track.path,
        '-map',
        '0:v:0',
        '-frames:v',
        '1',
        '-c',
        'copy',
        '-f',
        'null',
        '-',
      ]);
      expect(await track.lastModified(), originalModified);
      expect(
        (await workspace.list().toList()).map((file) => p.basename(file.path)),
        unorderedEquals(['歌.flac', 'cover.png']),
      );
    },
    skip: _native,
  );

  for (final format in {'ogg': 'libvorbis', 'opus': 'libopus'}.entries) {
    test(
      'writes and retains ${format.key} embedded artwork and stream tags',
      () async {
        final filename = p.join(workspace.path, '歌.${format.key}');
        await _run([
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=330:sample_rate=48000:duration=0.3',
          '-c:a',
          format.value,
          filename,
        ]);
        final artwork = p.join(workspace.path, 'cover.png');
        await _run([
          '-f',
          'lavfi',
          '-i',
          'color=blue:size=32x32',
          '-frames:v',
          '1',
          '-threads',
          '1',
          artwork,
        ]);
        final track = File(filename);
        final original = await _audioFingerprint(track);
        final writer = MusicTagWriter(executable: _ffmpeg);
        final first = await writer.write(filename, {
          'title': '第一首',
          'lyrics': '歌\n词',
        }, artworkPath: artwork);
        expect(first.warning, isNull);
        expect(first.didWriteFile, isTrue);
        final second = await writer.write(filename, {'album': '专辑'});
        expect(second.warning, isNull);
        expect(second.didWriteFile, isTrue);
        final tags = await _run([
          '-i',
          filename,
          '-map_metadata',
          '0:s:a:0',
          '-f',
          'ffmetadata',
          '-',
        ]);
        expect(tags.toLowerCase(), contains('title=第一首'));
        expect(tags.toLowerCase(), contains('album=专辑'));
        await _run([
          '-i',
          filename,
          '-map',
          '0:v:disp:attached_pic',
          '-frames:v',
          '1',
          '-c',
          'copy',
          '-f',
          'null',
          '-',
        ]);
        expect(await _audioFingerprint(track), original);
      },
      skip: _native,
    );
  }

  test(
    'AIFF uses ID3 for artist and lyrics and WAV reports unsupported lyrics',
    () async {
      final writer = MusicTagWriter(executable: _ffmpeg);
      for (final extension in ['aiff', 'wav']) {
        final filename = p.join(workspace.path, 'song.$extension');
        await _run([
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=330:sample_rate=48000:duration=0.3',
          filename,
        ]);
        final track = File(filename);
        final original = await _audioFingerprint(track);
        final result = await writer.write(filename, {
          'title': 'title',
          'artist': 'artist',
          'lyrics': 'lyrics',
        });
        expect(result.didWriteFile, isTrue);
        if (extension == 'wav') {
          expect(result.warning, contains('歌词'));
        } else {
          expect(result.warning, isNull);
        }
        expect(await _audioFingerprint(track), original);
      }
    },
    skip: _native,
  );

  test(
    'failed cover retains existing audio and records a text-only warning',
    () async {
      final track = await _createTrack(workspace);
      final artwork = File(p.join(workspace.path, 'bad.png'));
      await artwork.writeAsBytes(utf8.encode('not an image'));
      final previous = await _audioFingerprint(track);
      final result = await MusicTagWriter(executable: _ffmpeg)
          .write(track.path, {'title': 'text only'}, artworkPath: artwork.path);
      expect(result.didWriteFile, isTrue);
      expect(result.warning, contains('封面写入失败'));
      expect(await _audioFingerprint(track), previous);
    },
    skip: _native,
  );

  test('external edits made while FFmpeg runs are preserved', () async {
    final track = await _createTrack(workspace);
    final externallyWritten = [1, 3, 5, 7];
    final writer = MusicTagWriter(
      executable: _ffmpeg,
      beforeCommit: () => track.writeAsBytes(externallyWritten).then((_) {}),
    );
    await expectLater(
      writer.write(track.path, {'title': 'new'}),
      throwsA(
        isA<SourceFailure>().having(
          (e) => e.message,
          'message',
          contains('其他程序修改'),
        ),
      ),
    );
    expect(await track.readAsBytes(), externallyWritten);
    expect(await workspace.list().length, 1);
  }, skip: _native);

  test(
    'partial filesystem replacement restores original before disposing backup',
    () async {
      final track = await _createTrack(workspace);
      final original = await track.readAsBytes();
      final writer = MusicTagWriter(
        executable: _ffmpeg,
        publish: (temporary, target, backup) async {
          if (backup == null) {
            return publishAtomicFile(temporary, target, backup);
          }
          await File(target).rename(backup);
          return false;
        },
      );
      await expectLater(
        writer.write(track.path, {'title': 'new'}),
        throwsA(
          isA<SourceFailure>().having(
            (e) => e.message,
            'message',
            contains('已恢复'),
          ),
        ),
      );
      expect(await track.readAsBytes(), original);
      expect(await workspace.list().length, 1);
    },
    skip: _native,
  );

  test('cancel before publication leaves file untouched', () async {
    final track = await _createTrack(workspace);
    final original = await track.readAsBytes();
    final cancellation = ScanCancellation();
    final writer = MusicTagWriter(
      executable: _ffmpeg,
      beforeCommit: () async => cancellation.cancel(),
    );
    await expectLater(
      writer.write(track.path, {'title': 'new'}, cancellation: cancellation),
      throwsA(isA<ScanCancelled>()),
    );
    expect(await track.readAsBytes(), original);
    expect(await workspace.list().length, 1);
  }, skip: _native);
}

Future<File> _createTrack(Directory root) async {
  final file = File(p.join(root.path, '歌.flac'));
  await _run([
    '-f',
    'lavfi',
    '-i',
    'sine=frequency=330:sample_rate=48000:duration=0.3',
    '-metadata',
    'title=old',
    '-metadata',
    'copyright=original rights',
    file.path,
  ]);
  return file;
}

Future<String> _audioFingerprint(File file) =>
    _run(['-i', file.path, '-map', '0:a', '-c', 'copy', '-f', 'md5', '-']);

Future<String> _run(List<String> args) async {
  final result = await Process.run(_ffmpeg, [
    '-hide_banner',
    '-loglevel',
    'error',
    '-nostdin',
    ...args,
  ], stdoutEncoding: utf8);
  expect(result.exitCode, 0, reason: result.stderr.toString());
  return result.stdout as String;
}
