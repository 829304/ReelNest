import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/settings/application/library_backup_actions.dart';
import 'package:reelnest/features/settings/presentation/library_backup_settings.dart';
import 'package:reelnest/storage/library_backup_store.dart';
import 'package:reelnest/storage/runtime_storage_paths.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/app_confirmation_dialog.dart';
import 'package:reelnest/ui/widgets/settings_surfaces.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

void main() {
  testWidgets(
    'backup actions keep feedback and confirm the full restore scope',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('reelnest-backup-ui-');
      addTearDown(() => root.deleteSync(recursive: true));
      final store = _FakeBackupStore(_FakeRuntimeStoragePaths(root));
      XFile? selected;
      final restored = <File>[];
      final opened = <Directory>[];
      var created = 0;
      final actions = LibraryBackupActions(
        store: store,
        create: () async {
          created += 1;
          return File('${root.path}${Platform.pathSeparator}created.sqlite');
        },
        restore: (file) async => restored.add(file),
      );

      await _pumpSettings(
        tester,
        actions: actions,
        services: LibraryBackupUiServices(
          selectBackup: (_) async => selected,
          openDirectory: (directory) async => opened.add(directory),
        ),
      );

      expect(
        find.byKey(const ValueKey('library-backup-create')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('library-backup-restore')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('library-backup-open-location')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('library-backup-create')));
      await tester.pumpAndSettle();
      expect(created, 1);
      expect(find.text('数据库备份完成 · created.sqlite'), findsOneWidget);

      // Closing the native picker is not an operation and must not erase the
      // previous result.
      await tester.tap(find.byKey(const ValueKey('library-backup-restore')));
      await tester.pumpAndSettle();
      expect(find.text('数据库备份完成 · created.sqlite'), findsOneWidget);
      expect(restored, isEmpty);

      await tester.tap(
        find.byKey(const ValueKey('library-backup-open-location')),
      );
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(opened.single.path, endsWith('backups'));

      selected = XFile(
        '${root.path}${Platform.pathSeparator}ReelNest-backup.sqlite',
      );
      await tester.tap(find.byKey(const ValueKey('library-backup-restore')));
      await _pumpUntilDialog(tester);
      expect(find.byType(AppConfirmationDialog), findsOneWidget);
      expect(find.text('确认恢复数据库？'), findsOneWidget);
      for (final term in [
        'ReelNest-backup.sqlite',
        '播放记录',
        '喜欢',
        '想看',
        '评级',
        '视频集合',
        '登录凭据',
      ]) {
        expect(
          find.descendant(
            of: find.byType(AppConfirmationDialog),
            matching: find.textContaining(term),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey('app-confirmation-cancel')));
      await tester.pumpAndSettle();
      expect(restored, isEmpty);
      final restoreButton = tester.widget<SourceSheetButton>(
        find.byKey(const ValueKey('library-backup-restore')),
      );
      expect(restoreButton.focusNode?.hasFocus, isTrue);

      await tester.tap(find.byKey(const ValueKey('library-backup-restore')));
      await _pumpUntilDialog(tester);
      await tester.tap(find.byKey(const ValueKey('app-confirmation-confirm')));
      await tester.pumpAndSettle();
      expect(restored.map((file) => file.path), [selected.path]);
      expect(store.validated.map((file) => file.path), [
        selected.path,
        selected.path,
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('validation feedback and paths stay stable in compact layout', (
    tester,
  ) async {
    final sandbox = Directory.systemTemp.createTempSync(
      'reelnest-backup-compact-',
    );
    final root = Directory(
      '${sandbox.path}${Platform.pathSeparator}'
      'A very long portable application folder name for layout coverage',
    )..createSync();
    addTearDown(() => sandbox.deleteSync(recursive: true));
    final store = _FakeBackupStore(
      _FakeRuntimeStoragePaths(root),
    )..validationError = const LibraryBackupFailure('数据库结构与当前 ReelNest 版本不一致。');
    final selected = XFile(
      '${root.path}${Platform.pathSeparator}incompatible.sqlite',
    );
    final actions = LibraryBackupActions(
      store: store,
      create: () async => File(selected.path),
      restore: (_) async => fail('invalid backup must not be restored'),
    );

    await _pumpSettings(
      tester,
      actions: actions,
      services: LibraryBackupUiServices(
        selectBackup: (_) async => selected,
        openDirectory: (_) async {},
      ),
      width: 360,
      textScaler: const TextScaler.linear(2),
    );

    expect(find.byType(AppSettingsPathText), findsNWidgets(3));
    final surface = tester.getRect(
      find.byKey(const ValueKey('backup-surface')),
    );
    for (final key in [
      'library-backup-create',
      'library-backup-restore',
      'library-backup-open-location',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      expect(rect.left, greaterThanOrEqualTo(surface.left));
      expect(rect.right, lessThanOrEqualTo(surface.right));
    }

    await tester.tap(find.byKey(const ValueKey('library-backup-restore')));
    await tester.pumpAndSettle();
    expect(find.byType(AppConfirmationDialog), findsNothing);
    expect(find.text('数据库结构与当前 ReelNest 版本不一致。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpUntilDialog(WidgetTester tester) async {
  for (var i = 0; i < 20; i += 1) {
    await tester.pump(const Duration(milliseconds: 25));
    if (find.byType(AppConfirmationDialog).evaluate().isNotEmpty) return;
  }
  fail('restore confirmation did not appear');
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  required LibraryBackupActions actions,
  required LibraryBackupUiServices services,
  double width = 760,
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryBackupActionsProvider.overrideWithValue(actions),
        libraryBackupUiServicesProvider.overrideWithValue(services),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(textScaler: textScaler),
          child: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                key: const ValueKey('backup-surface'),
                width: width,
                child: const LibraryBackupSettings(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeBackupStore extends LibraryBackupStore {
  _FakeBackupStore(super.paths);

  final validated = <File>[];
  Object? validationError;

  @override
  Future<void> validate(File selection) async {
    validated.add(selection);
    final error = validationError;
    if (error != null) throw error;
  }
}

class _FakeRuntimeStoragePaths extends RuntimeStoragePaths {
  _FakeRuntimeStoragePaths(Directory root) : super(root: root, portable: true) {
    final library = Directory(
      '${root.path}${Platform.pathSeparator}userdata'
      '${Platform.pathSeparator}library',
    )..createSync(recursive: true);
    database = File('${library.path}${Platform.pathSeparator}reelnest.sqlite');
    backups = Directory('${library.path}${Platform.pathSeparator}backups')
      ..createSync();
    cacheDirectory = Directory('${root.path}${Platform.pathSeparator}cache')
      ..createSync();
  }

  late final File database;
  late final Directory backups;
  late final Directory cacheDirectory;

  @override
  Future<File> databaseFile() => Future.value(database);

  @override
  Future<Directory> databaseBackups() => Future.value(backups);

  @override
  Future<Directory> cache() => Future.value(cacheDirectory);
}
