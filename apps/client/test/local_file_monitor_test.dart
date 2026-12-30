import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/sources/filesystem/local_file_monitor.dart';

void main() {
  for (final perDirectory in [false, true]) {
    test(
      'real filesystem emits nested changes and stops after close (perDirectory=$perDirectory)',
      () async {
        if (Platform.isLinux && !perDirectory) return;
        final root = await Directory.systemTemp.createTemp('reelnest-watch-');
        final nested = await Directory(p.join(root.path, 'nested')).create();
        final changes = <LocalFileChange>[];
        final source = MediaSource(
          id: 'watch',
          kind: MediaSourceKind.localFolder,
          name: 'fixture',
          location: root.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        final monitor = await LocalFileMonitor.start(
          source,
          changes.add,
          perDirectory: perDirectory,
        );
        try {
          final video = await File(p.join(nested.path, 'one.mkv'))
              .writeAsString('fixture');
          await _until(() => changes.any((e) => p.equals(e.path, video.path)));
          final newDirectory = await Directory(p.join(root.path, 'new'))
              .create();
          await _until(
            () => changes.any(
              (e) => e.fullScan && p.equals(e.path, newDirectory.path),
            ),
          );
          // Allow the per-directory tree to register the newly created directory.
          await Future<void>.delayed(const Duration(milliseconds: 150));
          final newVideo = await File(p.join(newDirectory.path, 'two.mkv'))
              .writeAsString('fixture');
          await _until(
            () => changes.any((e) => p.equals(e.path, newVideo.path)),
          );
          await monitor.close();
          final count = changes.length;
          await video.writeAsString('after close');
          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(changes.length, count);
        } finally {
          await monitor.close();
          await root.delete(recursive: true);
        }
      },
    );
  }
  test('root removal requests a guarded full scan', () async {
    if (!Platform.isMacOS && !Platform.isLinux) return;
    final root = await Directory.systemTemp.createTemp('reelnest-watch-root-');
    final changes = <LocalFileChange>[];
    final source = MediaSource(
      id: 'root-watch',
      kind: MediaSourceKind.mountedNas,
      name: 'fixture',
      location: root.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final monitor = await LocalFileMonitor.start(source, changes.add);
    try {
      final offline = '${root.path}-offline';
      await root.rename(offline);
      await _until(
        () => changes.any(
          (change) => change.fullScan && p.equals(change.path, root.path),
        ),
      );
      await Directory(root.path).create();
      await _until(() => monitor.isActive);
      final recovered = await File(p.join(root.path, 'reconnected.mkv'))
          .writeAsString('fixture');
      await _until(() => changes.any((e) => p.equals(e.path, recovered.path)));
    } finally {
      await monitor.close();
      await Directory(root.path).delete(recursive: true);
      await Directory('${root.path}-offline').delete(recursive: true);
    }
  });

  test('mounted NAS watcher survives sustained nested file churn', () async {
    if (!Platform.isMacOS && !Platform.isLinux) return;
    final root = await Directory.systemTemp.createTemp('reelnest-watch-churn-');
    final folders = <Directory>[];
    for (var i = 0; i < 4; i++) {
      folders.add(await Directory(p.join(root.path, 'season-$i')).create());
    }
    final changes = <LocalFileChange>[];
    final errors = <Object>[];
    final source = MediaSource(
      id: 'nas-churn',
      kind: MediaSourceKind.mountedNas,
      name: 'fixture',
      location: root.path,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final monitor = await LocalFileMonitor.start(source, (change) {
      changes.add(change);
      if (change.error != null) errors.add(change.error!);
    });
    try {
      for (var i = 0; i < 80; i++) {
        final folder = folders[i % folders.length];
        await File(p.join(folder.path, 'episode-$i.mkv')).writeAsString('$i');
      }
      await _until(
        () => changes.where((change) => !change.fullScan).length >= 40,
      );
      expect(errors, isEmpty);
      expect(monitor.isActive, isTrue);
    } finally {
      await monitor.close();
      await root.delete(recursive: true);
    }
  });
}

Future<void> _until(bool Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for filesystem notification');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
