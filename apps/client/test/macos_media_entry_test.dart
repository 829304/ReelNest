import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/smb_location.dart';
import 'package:reelnest/platform/macos_network.dart';
import 'package:reelnest/platform/open_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  test('Finder keeps cold and warm opens ordered across a failure', () async {
    const channel = MethodChannel('reelnest/open_files');
    final first = Completer<void>();
    final release = Completer<void>();
    final dismissed = Completer<void>();
    final opened = <String>[];
    final errors = <Object>[];
    var calls = 0;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => ++calls == 1
          ? [
              {
                'path': 'first.mov',
                'bookmark': Uint8List.fromList([7]),
              },
              {'path': 'bad.mov'},
            ]
          : [
              {'path': 'last.mov'},
            ],
    );
    addTearDown(() {
      listenForOpenedFiles(null);
      messenger.setMockMethodCallHandler(channel, null);
    });
    listenForOpenedFiles(
      (path, {securityBookmark}) async {
        opened.add(path);
        if (path == 'first.mov') {
          expect(securityBookmark, [7]);
          first.complete();
          await release.future;
        }
        if (path == 'bad.mov') throw const SourceFailure('读取失败');
      },
      onError: (error) async {
        errors.add(error);
        await dismissed.future;
      },
    );
    await first.future.timeout(const Duration(seconds: 5));
    final pending = messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('pending')),
      null,
    );
    await Future<void>.delayed(Duration.zero);
    expect(opened, ['first.mov']);
    release.complete();
    await Future<void>.delayed(Duration.zero);
    expect(errors.single, isA<SourceFailure>());
    expect(opened, ['first.mov', 'bad.mov']);
    dismissed.complete();
    await pending;
    expect(opened, ['first.mov', 'bad.mov', 'last.mov']);
    expect(errors.single, isA<SourceFailure>());
  }, skip: !Platform.isMacOS);

  test(
    'SMB picker respects requested subfolder including resolved links',
    () async {
      const channel = MethodChannel('reelnest/macos_network');
      final root = await Directory.systemTemp.createTemp('reelnest-mount-');
      addTearDown(() => root.delete(recursive: true));
      final child = await Directory('${root.path}/Movies/Season')
          .create(recursive: true);
      final other = await Directory('${root.path}/Other').create();
      final link = await Link('${root.path}/Movies/alias').create(other.path);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments['address'], 'smb://nas/Media');
        return root.path;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final mac = MacosNetworkShare();
      final initial = await mac.mount(
        SmbLocation.parse('smb://nas/Media/Movies'),
      );
      expect(initial, await child.parent.resolveSymbolicLinks());
      expect(
        await mac.validate(initial, child.path),
        await child.resolveSymbolicLinks(),
      );
      for (final path in [other.path, link.path]) {
        await expectLater(
          mac.validate(initial, path),
          throwsA(isA<SourceFailure>()),
        );
      }
      final file = await File('${root.path}/not-a-folder.mkv')
          .writeAsString('x');
      await expectLater(
        mac.validate(initial, file.path),
        throwsA(
          isA<SourceFailure>().having(
            (error) => error.message,
            'message',
            '请选择 SMB 共享内的文件夹。',
          ),
        ),
      );
      await Directory(initial).rename('$initial-offline');
      await expectLater(
        mac.validate(initial, child.path),
        throwsA(
          isA<SourceFailure>().having(
            (error) => error.message,
            'message',
            'SMB 共享已断开，请重新挂载后再选择目录。',
          ),
        ),
      );
    },
    skip: !Platform.isMacOS,
  );
}
