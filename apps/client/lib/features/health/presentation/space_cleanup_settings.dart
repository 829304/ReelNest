import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../sources/application/source_providers.dart';
import '../application/maintenance_task_providers.dart';
import '../application/space_cleanup_providers.dart';

/// SettingsView.advancedSettings: one-click space cleanup.
class SpaceCleanupSettings extends ConsumerStatefulWidget {
  const SpaceCleanupSettings({super.key});

  @override
  ConsumerState<SpaceCleanupSettings> createState() =>
      _SpaceCleanupSettingsState();
}

class _SpaceCleanupSettingsState extends ConsumerState<SpaceCleanupSettings> {
  bool _running = false;
  String? _feedback;
  bool _error = false;

  Future<void> _cleanup() async {
    if (_running) return;
    setState(() {
      _running = true;
      _feedback = null;
      _error = false;
    });
    try {
      final summary = await ref.read(spaceCleanupActionProvider)();
      if (!mounted) return;
      setState(() => _feedback = summary);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _feedback = sourceErrorMessage(error);
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final maintenance = ref.watch(libraryMaintenanceStateProvider);
    final taskRunning =
        maintenance.asData?.value.tasks.any(
          (task) =>
              task.kind == LibraryMaintenanceKind.spaceCleanup && task.active,
        ) ??
        false;
    final busy = _running || taskRunning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        AppSettingsRow(
          title: '空间整理',
          icon: Icons.auto_awesome_rounded,
          trailing: SizedBox(
            width: 126 * textScale.clamp(1, 1.35),
            child: SourceSheetButton(
              key: const ValueKey('space-cleanup-action'),
              label: '一键清理',
              icon: const Icon(Icons.auto_awesome_rounded, size: 16),
              prominent: true,
              horizontalPadding: 12,
              onPressed: busy ? null : _cleanup,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const AppSettingsDescription(
          text: '清理不再使用的缓存和过旧的任务记录，给磁盘腾点空间；你的媒体文件不会被删除、移动或改名。',
        ),
        const SizedBox(height: 8),
        AppSettingsFeedbackSlot(
          key: const ValueKey('space-cleanup-feedback'),
          message: busy ? null : _feedback,
          busyLabel: busy ? '正在整理缓存和任务历史…' : null,
          error: _error,
        ),
      ],
    );
  }
}
