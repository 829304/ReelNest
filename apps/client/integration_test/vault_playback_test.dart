import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/presentation/player_window_app.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/vault/application/vault_controller.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/storage/runtime_storage_paths.dart';
import 'package:window_manager/window_manager.dart';

import '../test/support/track_video_fixture.dart';

SourceRepository _sources(String database) => SourceRepository(
  database: LibraryDatabase(NativeDatabase.createInBackground(File(database))),
  adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
);

Future<void> _child() async {
  await windowManager.ensureInitialized();
  final window = await WindowController.fromCurrentEngine();
  final args = jsonDecode(window.arguments) as Map<String, dynamic>;
  runApp(
    ProviderScope(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(
          _sources(args['database'] as String),
        ),
      ],
      child: PlayerWindowApp(window: window, arguments: args),
    ),
  );
}

void main(List<String> arguments) {
  if (arguments.isNotEmpty && arguments.first == 'multi_window') {
    WidgetsFlutterBinding.ensureInitialized();
    unawaited(_child());
    return;
  }
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'lock revokes real private playback and closes the player window',
    (tester) async {
      await windowManager.ensureInitialized();
      await RuntimeStoragePaths.current.prepare();
      final main = await WindowController.fromCurrentEngine();
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-vault-native-',
      );
      final database = p.join(sandbox.path, 'fixture.sqlite');
      final media = await Directory(p.join(sandbox.path, 'media')).create();
      final repository = _sources(database);
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          vaultCredentialProvider.overrideWithValue(_MemoryStore()),
        ],
      );
      WindowController? player;
      try {
        final file = await createTrackVideoFixture(
          p.join(media.path, 'Fixture.mkv'),
        );
        final source = await repository.add(
          kind: MediaSourceKind.localFolder,
          name: 'Private fixture',
          location: media.path,
          mediaType: SourceMediaType.privateCollection,
          minimumFileSize: 0,
        );
        await repository.scan(source.id);
        final vault = container.read(vaultProvider.notifier);
        await container.read(vaultProvider.future);
        await vault.setPin('1234', '1234');
        vault.lock();
        await main.setWindowMethodHandler((call) async {
          if (call.method == 'playbackChanged') return null;
          if (call.method != 'authorizeVaultPlayback') {
            throw MissingPluginException();
          }
          final args = call.arguments as Map;
          try {
            return await container.read(vaultPlaybackAccessProvider)((
              sourceId: args['sourceId'] as String,
              localId: args['localId'] as String,
            ));
          } on SourceFailure {
            return false;
          }
        });
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: Text('Vault fixture'))),
        );
        final payload = {
          'type': 'player',
          'database': database,
          'mainWindowId': main.windowId,
          'sourceId': source.id,
          'localId': p.basename(file.path),
        };
        final window = player = await WindowController.create(
          WindowConfiguration(
            arguments: jsonEncode(payload),
            hiddenAtLaunch: true,
          ),
        );

        Future<Map?> status() async {
          try {
            return await window
                    .invokeMethod('status')
                    .timeout(const Duration(seconds: 1))
                as Map?;
          } on WindowChannelException {
            return null;
          }
        }

        await _until(
          () async => (await status())?['error'] == vaultLockedFailure.message,
        );
        await vault.unlock('1234');
        await window
            .invokeMethod('play', payload)
            .timeout(const Duration(seconds: 30));
        await _until(() async => (await status())?['playing'] == true);
        vault.lock();
        await notifyPlayerVaultLock();
        await _until(
          () async => (await WindowController.getAll()).every(
            (candidate) => candidate.windowId != window.windowId,
          ),
        );
      } finally {
        if (player != null) {
          try {
            await player
                .invokeMethod('close')
                .timeout(const Duration(seconds: 5));
          } catch (_) {
            // A successful vault revocation has already closed the window.
          }
        }
        await main.setWindowMethodHandler(null);
        container.dispose();
        await repository.close();
        expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
        expect(p.basename(sandbox.path), startsWith('reelnest-vault-native-'));
        await sandbox.delete(recursive: true);
      }
    },
  );
}

Future<void> _until(Future<bool> Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for private player state');
}

class _MemoryStore implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> clear() async => value = null;
}
