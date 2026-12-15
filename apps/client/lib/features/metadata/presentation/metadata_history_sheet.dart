import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/settings_review_dialog.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/metadata_history_providers.dart';

class MetadataHistorySettings extends ConsumerWidget {
  const MetadataHistorySettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(metadataHistoryProvider);
    final count = history.isLoading ? null : history.asData?.value.recordCount;
    return SettingsReviewRow(
      title: '元数据历史',
      icon: Icons.history_rounded,
      buttonIcon: Icons.history_rounded,
      buttonKey: const ValueKey('metadata-history-open'),
      countLabel: count == null ? null : '$count 条可撤销记录',
      failed: history.hasError,
      onRetry: () => ref.invalidate(metadataHistoryProvider),
      dialogBuilder: (count ?? 0) > 0
          ? (_) => const MetadataHistorySheet()
          : null,
    );
  }
}

class MetadataHistorySheet extends ConsumerStatefulWidget {
  const MetadataHistorySheet({super.key});

  @override
  ConsumerState<MetadataHistorySheet> createState() =>
      _MetadataHistorySheetState();
}

class _MetadataHistorySheetState extends ConsumerState<MetadataHistorySheet> {
  int? _undoing;
  String? _error;

  Future<void> _undo(MetadataCorrectionBatch batch) async {
    if (_undoing != null || !batch.canUndo) return;
    setState(() {
      _undoing = batch.id;
      _error = null;
    });
    try {
      await ref.read(metadataHistoryRepositoryProvider).undo(batch);
    } catch (error) {
      if (mounted) setState(() => _error = _undoError(error));
    } finally {
      if (mounted) setState(() => _undoing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(metadataHistoryProvider);
    final palette = SourceSheetPalette.of(context);
    return SettingsReviewDialog(
      title: '元数据历史',
      subtitle: '查看最近的元数据订正，并按批次恢复原来的索引值。',
      note: '撤销的范围是 ReelNest 内部索引。已写回媒体文件或 NFO 的内容会保留。',
      icon: Icons.history_rounded,
      width: 680,
      busy: _undoing != null,
      operationError: _error,
      loadError: '元数据历史读取失败。',
      onRetry: () => ref.invalidate(metadataHistoryProvider),
      result: history,
      buildContent: (value) => value.batches.isEmpty
          ? const Center(child: Text('没有可撤销的元数据历史'))
          : ListView.separated(
              key: const ValueKey('metadata-history-list'),
              padding: const EdgeInsets.symmetric(vertical: 2),
              itemCount: value.batches.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final batch = value.batches[index];
                return _HistoryRow(
                  key: ValueKey(batch.id),
                  batch: batch,
                  palette: palette,
                  busy: _undoing == batch.id,
                  onUndo: batch.canUndo && _undoing == null
                      ? () => _undo(batch)
                      : null,
                );
              },
            ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.batch,
    required this.palette,
    required this.busy,
    required this.onUndo,
    super.key,
  });

  final MetadataCorrectionBatch batch;
  final SourceSheetPalette palette;
  final bool busy;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final fields = batch.fields.take(4).join('、');
    final summary = batch.fields.length > 4
        ? '$fields 等 ${batch.fields.length} 项'
        : fields.isEmpty
        ? '${batch.fields.length} 项字段'
        : fields;
    final localizations = MaterialLocalizations.of(context);
    final date = batch.createdAt.toLocal();
    final stamp =
        '${localizations.formatCompactDate(date)} '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.card,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  batch.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${batch.sourceLabel} · $summary',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.secondary),
                ),
                Text(
                  stamp,
                  style: TextStyle(fontSize: 11, color: palette.secondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SourceSheetButton(
            key: ValueKey('metadata-history-undo-${batch.id}'),
            label: busy
                ? '正在撤销…'
                : batch.canUndo
                ? '撤销'
                : '不可撤销',
            icon: const Icon(Icons.undo_rounded, size: 16),
            onPressed: onUndo,
          ),
        ],
      ),
    );
  }
}

class UndoMetadataCorrectionButton extends ConsumerStatefulWidget {
  const UndoMetadataCorrectionButton({required this.batch, super.key});

  final MetadataCorrectionBatch batch;

  @override
  ConsumerState<UndoMetadataCorrectionButton> createState() =>
      _UndoMetadataCorrectionButtonState();
}

class _UndoMetadataCorrectionButtonState
    extends ConsumerState<UndoMetadataCorrectionButton> {
  bool _busy = false;

  Future<void> _undo() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(metadataHistoryRepositoryProvider).undo(widget.batch);
      if (mounted) showAppToast(context, '已撤销最近一次元数据订正。');
    } catch (error) {
      if (mounted) {
        showAppToast(context, _undoError(error), kind: AppFeedbackKind.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '撤销最近元数据修正',
      child: SourceSheetButton(
        key: const ValueKey('metadata-undo-latest'),
        label: _busy ? '正在撤销…' : '撤销元数据',
        icon: const Icon(Icons.undo_rounded, size: 16),
        onPressed: _busy ? null : _undo,
      ),
    );
  }
}

String _undoError(Object error) =>
    error is SourceFailure ? error.message : '无法撤销此批元数据订正，请重试。';
