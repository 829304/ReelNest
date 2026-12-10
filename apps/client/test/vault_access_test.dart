import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/playback/application/transient_playback_resolver.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/vault/application/vault_controller.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/storage/portable_credential_store.dart';

ProviderContainer vaultContainer(CredentialStore credentials) =>
    ProviderContainer(
      overrides: [vaultCredentialProvider.overrideWithValue(credentials)],
    );

void main() {
  test(
    'PIN state persists locked and requires unlocking to change or remove',
    () async {
      final store = _MemoryVaultStore();
      final first = vaultContainer(store);
      addTearDown(first.dispose);
      expect((await first.read(vaultProvider.future)).configured, isFalse);
      final before = first.read(vaultProvider.notifier);
      await expectLater(
        before.setPin('0246', '0247'),
        throwsA(isA<SourceFailure>()),
      );
      await before.setPin('0246', '0246');
      expect(before.unlocked, isTrue);
      expect(store.value, isNot(contains('0246')));
      await before.rename('私密影片');

      final restarted = vaultContainer(store);
      addTearDown(restarted.dispose);
      final saved = await restarted.read(vaultProvider.future);
      expect(saved.configured, isTrue);
      expect(saved.unlocked, isFalse);
      expect(saved.name, '私密影片');
      final after = restarted.read(vaultProvider.notifier);
      await expectLater(
        after.setPin('3579', '3579'),
        throwsA(same(vaultLockedFailure)),
      );
      await expectLater(after.removePin(), throwsA(same(vaultLockedFailure)));
      await expectLater(after.unlock('0000'), throwsA(isA<SourceFailure>()));
      await after.unlock('0246');
      await after.setPin('3579', '3579');
      after.lock();
      await expectLater(after.unlock('0246'), throwsA(isA<SourceFailure>()));
      await after.unlock('3579');
      await after.removePin();
      expect(after.unlocked, isFalse);
      expect(restarted.read(vaultProvider).requireValue.configured, isFalse);
      expect(restarted.read(vaultProvider).requireValue.name, '私密影片');
    },
  );

  test('lock during an in-flight write does not reopen the vault', () async {
    final store = _MemoryVaultStore();
    final container = vaultContainer(store);
    addTearDown(container.dispose);
    await container.read(vaultProvider.future);
    final controller = container.read(vaultProvider.notifier);
    final written = Completer<void>();
    store.beforeWrite = written.future;
    final changing = controller.setPin('1234', '1234');
    await Future<void>.delayed(Duration.zero);
    controller.lock();
    written.complete();
    await changing;
    expect(controller.unlocked, isFalse);
    expect(container.read(vaultProvider).requireValue.configured, isTrue);
    await controller.unlock('1234');
    expect(controller.unlocked, isTrue);
  });

  test('source access and direct file path obey the vault lock', () async {
    final sandbox = await Directory.systemTemp.createTemp('reelnest-vault-');
    addTearDown(() async {
      expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
      expect(p.basename(sandbox.path), startsWith('reelnest-vault-'));
      await sandbox.delete(recursive: true);
    });
    final privateRoot = await Directory(p.join(sandbox.path, 'Vault')).create();
    final privateFile = await File(p.join(privateRoot.path, 'Secret.mkv'))
        .writeAsString('fixture');
    final publicRoot = await Directory(p.join(sandbox.path, 'Public')).create();
    final sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
    );
    addTearDown(sources.close);
    final private = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Private title',
      location: privateRoot.path,
      mediaType: SourceMediaType.privateCollection,
      minimumFileSize: 0,
    );
    final public = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Public title',
      location: publicRoot.path,
      minimumFileSize: 0,
    );
    final identity = (sourceId: private.id, localId: 'Secret.mkv');
    expect(await vaultFileIdentity(sources, privateFile.path), identity);
    await sources.scan(private.id);
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        vaultCredentialProvider.overrideWithValue(_MemoryVaultStore()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(vaultProvider.future);
    final controller = container.read(vaultProvider.notifier);
    final authorize = container.read(vaultPlaybackAccessProvider);
    final detail = sourceMediaDetailProvider(identity);
    final subscription = container.listen(detail, (_, _) {});
    addTearDown(subscription.close);
    expect(
      await authorize((sourceId: public.id, localId: 'public.mkv')),
      isFalse,
    );
    await expectLater(authorize(identity), throwsA(same(vaultLockedFailure)));
    await expectLater(
      container.read(detail.future),
      throwsA(same(vaultLockedFailure)),
    );
    await controller.setPin('1234', '1234');
    expect(await authorize(identity), isTrue);
    expect((await container.read(detail.future)).identity, identity);
    controller.lock();
    await expectLater(authorize(identity), throwsA(same(vaultLockedFailure)));
    await expectLater(
      container.read(detail.future),
      throwsA(same(vaultLockedFailure)),
    );
  });

  test('Windows DPAPI saves the verifier outside the SQLite library', () async {
    final sandbox = await Directory.systemTemp.createTemp(
      'reelnest-vault-dpapi-',
    );
    addTearDown(() async {
      expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
      expect(p.basename(sandbox.path), startsWith('reelnest-vault-dpapi-'));
      await sandbox.delete(recursive: true);
    });
    final directory = await Directory(p.join(sandbox.path, 'credentials'))
        .create();
    CredentialStore open() => PortableCredentialStore(
      directory: () async => directory,
      key: 'vault-test',
    );
    final first = vaultContainer(open());
    addTearDown(first.dispose);
    await first.read(vaultProvider.future);
    await first.read(vaultProvider.notifier).setPin('01234567', '01234567');
    final file = (await directory.list().toList()).single as File;
    expect(p.extension(file.path), '.bin');
    expect(
      String.fromCharCodes(await file.readAsBytes()),
      isNot(contains('digest')),
    );
    final next = vaultContainer(open());
    addTearDown(next.dispose);
    expect((await next.read(vaultProvider.future)).unlocked, isFalse);
    await next.read(vaultProvider.notifier).unlock('01234567');
    expect(next.read(vaultProvider.notifier).unlocked, isTrue);
  }, skip: !Platform.isWindows);
}

class _MemoryVaultStore implements CredentialStore {
  String? value;
  Future<void>? beforeWrite;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    await beforeWrite;
    this.value = value;
  }

  @override
  Future<void> clear() async => value = null;
}
