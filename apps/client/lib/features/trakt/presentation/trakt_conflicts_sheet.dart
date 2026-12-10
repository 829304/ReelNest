import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_sheet.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/trakt_providers.dart';

class TraktConflictsSettingsRow extends ConsumerWidget {
  const TraktConflictsSettingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflicts = ref.watch(traktConflictsProvider);
    final count = conflicts.isLoading ? null : conflicts.asData?.value.length;
    return AppSettingsRow(
      title: '同步冲突',
      icon: Icons.account_tree_outlined,
      trailing: Wrap(
        spacing: 10,
        runSpacing: 6,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            count != null
                ? '$count 个待处理'
                : conflicts.hasError
                ? '读取失败'
                : '正在读取…',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          SourceSheetButton(
            key: const ValueKey('trakt-conflicts-open'),
            label: conflicts.hasError ? '重试' : '查看',
            icon: const Icon(Icons.list_alt_rounded, size: 17),
            onPressed: conflicts.hasError
                ? () => ref.invalidate(traktConflictsProvider)
                : (count ?? 0) > 0
                ? () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const TraktConflictsSheet(),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class TraktConflictsSheet extends ConsumerStatefulWidget {
  const TraktConflictsSheet({super.key});

  @override
  ConsumerState<TraktConflictsSheet> createState() =>
      _TraktConflictsSheetState();
}

class _TraktConflictsSheetState extends ConsumerState<TraktConflictsSheet> {
  (MediaIdentity, TraktField)? _processing;
  String? _error;

  Future<void> _resolve(
    TraktConflict conflict,
    TraktResolution resolution,
  ) async {
    if (_processing != null) return;
    setState(() {
      _processing = (conflict.identity, conflict.field);
      _error = null;
    });
    try {
      await ref.read(traktProvider.notifier).resolve(conflict, resolution);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is SourceFailure ? error.message : '处理冲突失败，请重试。';
        });
      }
    } finally {
      if (mounted) setState(() => _processing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conflicts = ref.watch(traktConflictsProvider);
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return PopScope(
      canPop: _processing == null,
      child: Dialog(
        backgroundColor: palette.page,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.border),
        ),
        child: SizedBox(
          width: 720,
          height: 660,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetHeader(
                  title: '同步冲突',
                  subtitle: '处理 ReelNest 和 Trakt 的已看、想看差异。',
                  icon: Icon(
                    Icons.account_tree_outlined,
                    size: 30,
                    color: palette.selectedTint,
                  ),
                ),
                AppInfoNote(
                  text: '采用远端会更新 ReelNest 索引，保留本地会把此项状态写回 Trakt。',
                  icon: const Icon(Icons.info_outline, size: 14),
                  surface: palette.staticSurface,
                  border: palette.border,
                  iconTint: palette.selectedTint,
                  textColor: palette.secondary,
                ),
                const SizedBox(height: 12),
                if (_error case final error?) ...[
                  AppInlineNotice(message: error, kind: AppFeedbackKind.error),
                  const SizedBox(height: 10),
                ],
                Expanded(
                  child: conflicts.when(
                    skipLoadingOnReload: false,
                    skipLoadingOnRefresh: false,
                    loading: () => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    error: (_, _) => Center(
                      child: AppSettingsNotice(
                        message: '同步冲突读取失败。',
                        error: true,
                        actionLabel: '重试',
                        onAction: () => ref.invalidate(traktConflictsProvider),
                      ),
                    ),
                    data: (entries) => entries.isEmpty
                        ? const Center(child: Text('没有待处理冲突'))
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            itemCount: entries.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final conflict = entries[index];
                              final identity = (
                                conflict.identity,
                                conflict.field,
                              );
                              return _ConflictRow(
                                key: ValueKey(identity),
                                conflict: conflict,
                                palette: palette,
                                busy: _processing == identity,
                                onResolve: _processing != null
                                    ? null
                                    : (resolution) =>
                                          _resolve(conflict, resolution),
                              );
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                AppSheetActionFooter(
                  panelBorder: palette.panelBorder,
                  solarLightTint: palette.solar,
                  actions: [
                    SourceSheetButton(
                      label: '完成',
                      icon: const Icon(Icons.check_rounded, size: 16),
                      prominent: true,
                      onPressed: _processing == null
                          ? () => Navigator.pop(context)
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConflictRow extends StatelessWidget {
  const _ConflictRow({
    required this.conflict,
    required this.palette,
    required this.busy,
    required this.onResolve,
    super.key,
  });

  final TraktConflict conflict;
  final SourceSheetPalette palette;
  final bool busy;
  final ValueChanged<TraktResolution>? onResolve;

  String _value(bool enabled) => switch (conflict.field) {
    TraktField.watched => enabled ? '已看' : '未看',
    TraktField.watchlist => enabled ? '想看' : '未加入想看',
  };

  @override
  Widget build(BuildContext context) {
    Widget valueBox(String name, bool value) => Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.control,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(name, style: TextStyle(fontSize: 11, color: palette.secondary)),
          Text(_value(value)),
        ],
      ),
    );
    Widget action(String label, IconData icon, TraktResolution resolution) =>
        SourceSheetButton(
          label: label,
          icon: Icon(icon, size: 16),
          onPressed: onResolve == null ? null : () => onResolve!(resolution),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.card,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.iconChip,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    'Trakt',
                    style: TextStyle(color: palette.selectedTint),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      conflict.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      conflict.field.label,
                      style: TextStyle(fontSize: 12, color: palette.secondary),
                    ),
                  ],
                ),
              ),
              if (busy) const Text('处理中…'),
            ],
          ),
          Row(
            children: [
              Expanded(child: valueBox('本地', conflict.localValue)),
              const SizedBox(width: 10),
              Expanded(child: valueBox('远端', conflict.remoteValue)),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              action(
                '保留本地',
                Icons.desktop_windows_outlined,
                TraktResolution.keepLocal,
              ),
              action('采用远端', Icons.cloud_outlined, TraktResolution.useRemote),
              action(
                '忽略',
                Icons.visibility_off_outlined,
                TraktResolution.ignore,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
