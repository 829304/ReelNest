import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/app/router.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/vault/application/vault_controller.dart';
import 'package:reelnest/features/vault/presentation/vault_page.dart';
import 'package:reelnest/features/vault/presentation/vault_settings.dart';
import 'package:reelnest/shell/sidebar_components.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/app_form_dialog.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

void main() {
  Future<void> enterPin(WidgetTester tester, String value) async {
    final keys = {
      '0': LogicalKeyboardKey.digit0,
      '1': LogicalKeyboardKey.digit1,
      '2': LogicalKeyboardKey.digit2,
      '3': LogicalKeyboardKey.digit3,
      '4': LogicalKeyboardKey.digit4,
      '5': LogicalKeyboardKey.digit5,
      '6': LogicalKeyboardKey.digit6,
      '7': LogicalKeyboardKey.digit7,
      '8': LogicalKeyboardKey.digit8,
      '9': LogicalKeyboardKey.digit9,
    };
    for (final digit in value.characters) {
      await tester.sendKeyEvent(keys[digit]!);
      await tester.pump();
    }
  }

  testWidgets('direct keyboard flow sets confirms locks and unlocks the PIN', (
    tester,
  ) async {
    final harness = _VaultHarness();
    addTearDown(harness.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: VaultPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final directFocus = find.byKey(const ValueKey('vault-direct-pin-focus'));
    expect(directFocus, findsOneWidget);
    expect(tester.widget<Focus>(directFocus).focusNode?.hasFocus, isTrue);
    expect(find.byType(TextField), findsNothing);

    await enterPin(tester, '1234');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('再次输入密码'), findsOneWidget);

    await enterPin(tester, '1234');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vault-lock-now')), findsOneWidget);
    expect(harness.container.read(vaultProvider).requireValue.unlocked, isTrue);

    await tester.tap(find.byKey(const ValueKey('vault-lock-now')));
    await tester.pumpAndSettle();
    expect(find.text('保险库已锁定'), findsOneWidget);
    expect(tester.widget<Focus>(directFocus).focusNode?.hasFocus, isTrue);

    await enterPin(tester, '0000');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('密码不正确'), findsOneWidget);

    await enterPin(tester, '1234');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vault-lock-now')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unlocked vault combines media from every private source', (
    tester,
  ) async {
    final harness = (await tester.runAsync(() async {
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-vault-ui-',
      );
      addTearDown(() async {
        expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
        expect(p.basename(sandbox.path), startsWith('reelnest-vault-ui-'));
        await sandbox.delete(recursive: true);
      });
      final harness = _VaultHarness(
        adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      );
      addTearDown(harness.dispose);
      await _privateSource(harness.repository, sandbox, 'First', 'Alpha.mp4');
      await _privateSource(harness.repository, sandbox, 'Second', 'Beta.mp4');
      await harness.unlock('2468');
      return harness;
    }))!;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: VaultPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LocalMediaCard), findsNWidgets(2));
    expect(
      tester
          .widgetList<LocalMediaCard>(find.byType(LocalMediaCard))
          .map((card) => p.basename(card.item.identity.localId))
          .toSet(),
      {'Alpha.mp4', 'Beta.mp4'},
    );
    expect(
      tester
          .widgetList<LocalMediaCard>(find.byType(LocalMediaCard))
          .map((card) => card.source.name)
          .toSet(),
      {'First', 'Second'},
    );
    await tester.tap(find.byKey(const ValueKey('vault-lock-now')));
    await tester.pumpAndSettle();
    expect(find.byType(LocalMediaCard), findsNothing);
    expect(
      find.byKey(const ValueKey('vault-direct-pin-focus')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'private source descendant keeps the vault sidebar entry selected',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final fixture = (await tester.runAsync(() async {
        final sandbox = await Directory.systemTemp.createTemp(
          'reelnest-vault-nav-',
        );
        addTearDown(() async {
          expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
          expect(p.basename(sandbox.path), startsWith('reelnest-vault-nav-'));
          await sandbox.delete(recursive: true);
        });
        final harness = _VaultHarness(
          adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
        );
        addTearDown(harness.dispose);
        final source = await _privateSource(
          harness.repository,
          sandbox,
          'Private source',
          'Hidden.mp4',
        );
        return (harness: harness, source: source);
      }))!;
      final (:harness, :source) = fixture;
      final router = createRouter(
        initialLocation: '/sources/${Uri.encodeComponent(source.id)}',
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final vaultRow = find.byKey(const ValueKey('nav-保险库'));
      expect(vaultRow, findsOneWidget);
      expect(tester.widget<AppSidebarRow>(vaultRow).selected, isTrue);
      expect(find.byKey(const ValueKey('vault-return')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('settings PIN dialog disables submit until both values match', (
    tester,
  ) async {
    final harness = _VaultHarness();
    addTearDown(harness.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(width: 800, child: VaultSettings()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vault-settings-pin')));
    await tester.pumpAndSettle();

    SourceSheetButton submit() => tester.widget<SourceSheetButton>(
      find.byKey(const ValueKey('vault-dialog-submit')),
    );
    expect(submit().onPressed, isNull);
    expect(find.byType(AppFormDialog), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.first, '1234');
    await tester.pump();
    expect(submit().onPressed, isNull);
    await tester.enterText(fields.last, '4321');
    await tester.pump();
    expect(submit().onPressed, isNull);
    await tester.enterText(fields.last, '1234');
    await tester.pump();
    expect(submit().onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}

Future<MediaSource> _privateSource(
  SourceRepository repository,
  Directory sandbox,
  String name,
  String filename,
) async {
  final directory = await Directory(p.join(sandbox.path, name)).create();
  await File(p.join(directory.path, filename)).writeAsString('fixture');
  final source = await repository.add(
    kind: MediaSourceKind.localFolder,
    name: name,
    location: directory.path,
    mediaType: SourceMediaType.privateCollection,
    minimumFileSize: 0,
  );
  await repository.scan(source.id);
  return source;
}

class _VaultHarness {
  _VaultHarness({Map<MediaSourceKind, SourceAdapter>? adapters})
    : repository = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: adapters ?? const {},
      ),
      credentials = _MemoryVaultStore() {
    container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(repository),
        vaultCredentialProvider.overrideWithValue(credentials),
      ],
    );
  }

  final SourceRepository repository;
  final _MemoryVaultStore credentials;
  late final ProviderContainer container;

  Future<void> unlock(String pin) async {
    await container.read(vaultProvider.future);
    await container.read(vaultProvider.notifier).setPin(pin, pin);
  }

  Future<void> dispose() async {
    container.dispose();
    await repository.close();
  }
}

class _MemoryVaultStore implements CredentialStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> clear() async => value = null;
}
