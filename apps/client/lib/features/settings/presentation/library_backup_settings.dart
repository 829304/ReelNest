import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../platform/external_links.dart';
import '../../../storage/library_backup_store.dart';
import '../../../storage/library_database.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/library_backup_actions.dart';

class LibraryBackupUiServices {
  const LibraryBackupUiServices({
    required this.selectBackup,
    required this.openDirectory,
  });

  final Future<XFile?> Function(Directory directory) selectBackup;
  final Future<void> Function(Directory directory) openDirectory;
}

Future<XFile?> _selectBackup(Directory directory) => openFile(
  initialDirectory: directory.path,
  confirmButtonText: '选择备份',
  acceptedTypeGroups: const [
    XTypeGroup(label: 'SQLite 备份', extensions: ['sqlite']),
  ],
);

final libraryBackupUiServicesProvider = Provider<LibraryBackupUiServices>(
  (_) => LibraryBackupUiServices(
    selectBackup: _selectBackup,
    openDirectory: openLocalDirectory,
  ),
);

final _locationsProvider = FutureProvider.autoDispose((ref) async {
  final paths = ref.watch(libraryBackupActionsProvider)!.store.paths;
  return (
    database: (await paths.databaseFile()).path,
    backups: (await paths.databaseBackups()).path,
    cache: (await paths.cache()).path,
  );
});

class LibraryBackupSettings extends ConsumerStatefulWidget {
  const LibraryBackupSettings({super.key});

  @override
  ConsumerState<LibraryBackupSettings> createState() =>
      _LibraryBackupSettingsState();
}

class _LibraryBackupSettingsState extends ConsumerState<LibraryBackupSettings> {
  String? _busy;
  LibraryRestoreFeedback? _feedback;
  late final FocusNode _restoreFocusNode;

  @override
  void initState() {
    super.initState();
    _restoreFocusNode = FocusNode(debugLabel: 'restore database backup');
  }

  @override
  void dispose() {
    _restoreFocusNode.dispose();
    super.dispose();
  }

  Future<void> _run(
    String label,
    String failure,
    Future<void> Function() operation,
  ) async {
    if (_busy != null) return;
    setState(() {
      _busy = label;
      _feedback = null;
    });
    try {
      await operation();
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _feedback = (
          message: error is LibraryBackupFailure ? error.message : failure,
          error: true,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _create(LibraryBackupActions actions) =>
      _run('正在备份数据库…', '数据库备份失败，请检查备份目录权限和可用空间。', () async {
        final file = await actions.create();
        if (!mounted) return;
        setState(
          () => _feedback = (
            message: '数据库备份完成 · ${p.basename(file.path)}',
            error: false,
          ),
        );
      });

  Future<void> _restore(LibraryBackupActions actions) async {
    if (_busy != null) return;
    try {
      setState(() => _busy = '正在选择备份…');
      final directory = await actions.store.paths.databaseBackups();
      final selected = await ref
          .read(libraryBackupUiServicesProvider)
          .selectBackup(directory);
      if (!mounted || selected == null) return;
      final file = File(selected.path);
      setState(() => _busy = '正在检查备份…');
      await actions.store.validate(file);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AppConfirmationDialog(
          title: '确认恢复数据库？',
          message:
              '当前数据库会先自动备份，然后从 ${p.basename(file.path)} 恢复。'
              '正在播放的媒体和扫描任务会停止；媒体索引、播放记录、喜欢、想看、'
              '评级和视频集合将恢复为备份中的状态。媒体文件和单独保存的'
              '登录凭据不会被修改。',
          confirmLabel: '恢复',
          destructive: true,
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() {
        _busy = '正在恢复数据库…';
        _feedback = null;
      });
      await actions.restore(file);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _feedback = (
          message: error is LibraryBackupFailure
              ? error.message
              : '数据库恢复失败，请检查备份文件、目录权限及可用空间。',
          error: true,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = null);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _restoreFocusNode.requestFocus();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = ref.watch(libraryBackupActionsProvider);
    if (actions == null) return const SizedBox.shrink();
    final locations = ref.watch(_locationsProvider);
    final value = locations.value;
    final feedback = _busy == null ? (_feedback ?? actions.feedback) : null;
    final enabled = _busy == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        const AppSettingsRow(
          title: '数据库版本',
          icon: Icons.tag,
          trailing: Text('Schema v${LibraryDatabase.currentSchemaVersion}'),
        ),
        const SizedBox(height: 12),
        AppSettingsRow(
          title: '数据库备份',
          icon: Icons.storage_outlined,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              SourceSheetButton(
                key: const ValueKey('library-backup-create'),
                label: '立即备份',
                icon: const Icon(Icons.save_alt, size: 16),
                prominent: true,
                horizontalPadding: 12,
                onPressed: enabled ? () => _create(actions) : null,
              ),
              SourceSheetButton(
                key: const ValueKey('library-backup-restore'),
                label: '从备份恢复…',
                icon: const Icon(Icons.restore, size: 16),
                horizontalPadding: 12,
                focusNode: _restoreFocusNode,
                onPressed: enabled ? () => _restore(actions) : null,
              ),
              SourceSheetButton(
                key: const ValueKey('library-backup-open-location'),
                label: '打开位置',
                icon: const Icon(Icons.folder_open_outlined, size: 16),
                horizontalPadding: 12,
                onPressed: enabled
                    ? () => _run('正在打开备份目录…', '无法打开备份目录。', () async {
                        final directory = await actions.store.paths
                            .databaseBackups();
                        await ref
                            .read(libraryBackupUiServicesProvider)
                            .openDirectory(directory);
                      })
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const AppSettingsDescription(
          text: '备份包含媒体索引与使用记录，不包含媒体文件及单独保存的登录凭据。恢复前会自动创建安全备份。',
        ),
        const SizedBox(height: 12),
        if (value != null) ...[
          _pathRow('数据库位置', Icons.storage, value.database),
          const SizedBox(height: 10),
          _pathRow('备份位置', Icons.folder_outlined, value.backups),
          const SizedBox(height: 10),
          _pathRow('缓存位置', Icons.folder_outlined, value.cache),
          const SizedBox(height: 8),
        ],
        AppSettingsFeedbackSlot(
          key: const ValueKey('library-backup-feedback'),
          message:
              feedback?.message ?? (locations.hasError ? '无法读取存储位置。' : null),
          busyLabel: _busy,
          error: feedback?.error ?? locations.hasError,
        ),
      ],
    );
  }

  Widget _pathRow(String title, IconData icon, String path) => AppSettingsRow(
    title: title,
    icon: icon,
    trailing: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: AppSettingsPathText(text: path),
    ),
  );
}
