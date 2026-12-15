import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';

import 'test_database.dart';

/// Two indexed files for testing player settings across video switches.
/// Register cleanup as resources are acquired, even if setup fails.
Future<(SourceRepository, MediaIdentity)> indexedVideoPair(
  String prefix,
) async {
  final sandbox = await Directory.systemTemp.createTemp(prefix);
  addTearDown(() async {
    expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
    expect(p.basename(sandbox.path), startsWith(prefix));
    await sandbox.delete(recursive: true);
  });
  for (final name in ['First.mkv', 'Second.mkv']) {
    await File(p.join(sandbox.path, name)).writeAsString('fixture');
  }
  final sources = localMemorySources(volume: 'fixture-volume');
  addTearDown(sources.close);
  final source = await sources.add(
    kind: MediaSourceKind.localFolder,
    name: 'Fixture',
    location: sandbox.path,
    minimumFileSize: 0,
  );
  await sources.scan(source.id);
  return (sources, (sourceId: source.id, localId: 'First.mkv'));
}

/// Tests can replace the session. Always release the last one before the DB.
void closeTestPlayerAfterTest(PlaybackSession Function() current) {
  addTearDown(() async {
    final session = current();
    await session.close(discardProgress: true);
    session.dispose();
  });
}
