import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/sources/filesystem/local_file_monitor.dart';

void main() {
  test(
    'mountedNas watcher survives a long file-event run and root loss',
    () async {
      if (!Platform.isMacOS) return;
      final supplied = Platform.environment['NAS_MONITOR_ROOT'];
      final owned = supplied == null;
      final root = owned
          ? await Directory.systemTemp.createTemp('reelnest-nas-long-')
          : Directory(supplied);
      if (!await root.exists()) fail('NAS_MONITOR_ROOT does not exist');
      final folders = <Directory>[];
      for (var i = 0; i < 6; i++) {
        folders.add(await Directory(p.join(root.path, 'set-$i')).create());
      }
      final changes = <LocalFileChange>[];
      final errors = <Object>[];
      final source = MediaSource(
        id: 'nas-long',
        kind: MediaSourceKind.mountedNas,
        name: 'NAS long run',
        location: root.path,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final monitor = await LocalFileMonitor.start(source, (change) {
        changes.add(change);
        if (change.error != null) errors.add(change.error!);
      });
      try {
        final deadline = DateTime.now().add(const Duration(seconds: 45));
        var sequence = 0;
        while (DateTime.now().isBefore(deadline)) {
          final folder = folders[sequence % folders.length];
          final file = File(p.join(folder.path, 'item-${sequence % 40}.mkv'));
          await file.writeAsString('$sequence', flush: true);
          if (sequence % 25 == 0) {
            final transient = await Directory(
              p.join(root.path, 'transient-$sequence'),
            ).create();
            await File(p.join(transient.path, 'probe.mkv')).writeAsString('x');
            await transient.delete(recursive: true);
          }
          sequence++;
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        expect(errors, isEmpty);
        expect(changes.where((change) => !change.fullScan), isNotEmpty);
        expect(monitor.isActive, isTrue);

        final offline = '${root.path}-offline';
        await root.rename(offline);
        await _until(
          () => changes.any(
            (change) => change.fullScan && p.equals(change.path, root.path),
          ),
          timeout: const Duration(seconds: 8),
        );
        await _until(
          () => !monitor.isActive,
          timeout: const Duration(seconds: 2),
        );
        await Directory(root.path).create();
        await _until(
          () => monitor.isActive,
          timeout: const Duration(seconds: 8),
        );
      } finally {
        await monitor.close();
        if (await Directory(root.path).exists()) {
          await Directory(root.path).delete(recursive: true);
        }
        if (owned && await Directory('${root.path}-offline').exists()) {
          await Directory('${root.path}-offline').delete(recursive: true);
        }
      }
    },
    timeout: const Timeout(Duration(seconds: 70)),
  );
}

Future<void> _until(
  bool Function() predicate, {
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for filesystem notification');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}
