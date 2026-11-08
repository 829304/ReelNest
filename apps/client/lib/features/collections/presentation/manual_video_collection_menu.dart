import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../sources/application/source_providers.dart';
import '../application/manual_video_collection_providers.dart';
import 'manual_video_collection_editor.dart';

class ManualVideoCollectionAddMenuItem extends ConsumerWidget {
  const ManualVideoCollectionAddMenuItem({
    required this.items,
    this.currentCollectionId,
    this.actionContext,
    super.key,
  });

  final List<MediaIdentity> items;
  final String? currentCollectionId;
  final BuildContext? actionContext;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections =
        ref.watch(manualVideoCollectionsProvider).value ?? const [];
    final selected = items.toSet();
    final stableContext = actionContext ?? context;
    final repository = ref.read(manualVideoCollectionRepositoryProvider);
    return SubmenuButton(
      key: const ValueKey('manual-collection-add-menu'),
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('manual-collection-create-and-add'),
          leadingIcon: const Icon(Icons.add_rounded, size: 16),
          onPressed: () => unawaited(
            _run(stableContext, () async {
              final edit = await showManualVideoCollectionEditor(stableContext);
              if (edit == null) return;
              await repository.create(
                name: edit.name,
                items: items,
                showOnHome: edit.showOnHome,
              );
              if (stableContext.mounted) {
                showAppToast(
                  stableContext,
                  '集合“${edit.name}”已创建',
                  kind: AppFeedbackKind.success,
                );
              }
            }),
          ),
          child: const Text('新建集合并加入'),
        ),
        if (collections.isNotEmpty) const Divider(),
        for (final collection in collections)
          MenuItemButton(
            key: ValueKey('manual-collection-add-${collection.id}'),
            leadingIcon: collection.itemIds.toSet().containsAll(selected)
                ? const Icon(Icons.check_rounded, size: 16)
                : const SizedBox(width: 16),
            onPressed:
                collection.id == currentCollectionId ||
                    collection.itemIds.toSet().containsAll(selected)
                ? null
                : () => unawaited(
                    _run(stableContext, () async {
                      await repository.add(collection.id, items);
                      if (stableContext.mounted) {
                        showAppToast(
                          stableContext,
                          '已加入“${collection.name}”',
                          kind: AppFeedbackKind.success,
                        );
                      }
                    }),
                  ),
            child: Text(collection.name),
          ),
      ],
      child: const Text('加入集合'),
    );
  }
}

class ManualVideoCollectionOrderMenuItem extends ConsumerWidget {
  const ManualVideoCollectionOrderMenuItem({
    required this.collectionId,
    required this.items,
    this.actionContext,
    super.key,
  });

  final String collectionId;
  final List<MediaIdentity> items;
  final BuildContext? actionContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections =
        ref.watch(manualVideoCollectionsProvider).value ?? const [];
    final collection = collections
        .where((value) => value.id == collectionId)
        .firstOrNull;
    final stableContext = actionContext ?? context;
    final repository = ref.read(manualVideoCollectionRepositoryProvider);
    bool changes(ManualVideoCollectionMove move) {
      if (collection == null) return false;
      final reordered = collection.reorderedItemIds(items, move);
      return !listIdentityEquals(reordered, collection.itemIds);
    }

    Future<void> reorder(ManualVideoCollectionMove move) async {
      try {
        await repository.reorder(collectionId, items, move);
      } catch (error) {
        if (stableContext.mounted) {
          showAppToast(
            stableContext,
            sourceErrorMessage(error),
            kind: AppFeedbackKind.error,
          );
        }
      }
    }

    Widget action(String label, ManualVideoCollectionMove move) =>
        MenuItemButton(
          onPressed: changes(move) ? () => unawaited(reorder(move)) : null,
          child: Text(label),
        );
    return SubmenuButton(
      key: const ValueKey('manual-collection-order-menu'),
      menuChildren: [
        action('移到顶部', ManualVideoCollectionMove.moveToTop),
        action('上移', ManualVideoCollectionMove.moveUp),
        action('下移', ManualVideoCollectionMove.moveDown),
        action('移到底部', ManualVideoCollectionMove.moveToBottom),
      ],
      child: const Text('调整集合顺序'),
    );
  }
}

class ManualVideoCollectionRemoveMenuItem extends ConsumerWidget {
  const ManualVideoCollectionRemoveMenuItem({
    required this.collectionId,
    required this.items,
    this.onRemoved,
    this.actionContext,
    super.key,
  });

  final String collectionId;
  final List<MediaIdentity> items;
  final VoidCallback? onRemoved;
  final BuildContext? actionContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stableContext = actionContext ?? context;
    final repository = ref.read(manualVideoCollectionRepositoryProvider);
    return MenuItemButton(
      key: const ValueKey('manual-collection-remove-items'),
      leadingIcon: const Icon(Icons.remove_circle_outline_rounded, size: 16),
      onPressed: () => unawaited(() async {
        try {
          await repository.remove(collectionId, items);
          onRemoved?.call();
          if (stableContext.mounted) {
            showAppToast(
              stableContext,
              items.length == 1 ? '已从集合移除' : '已从集合移除 ${items.length} 项',
              kind: AppFeedbackKind.success,
            );
          }
        } catch (error) {
          if (stableContext.mounted) {
            showAppToast(
              stableContext,
              sourceErrorMessage(error),
              kind: AppFeedbackKind.error,
            );
          }
        }
      }()),
      child: const Text('从集合移除'),
    );
  }
}

bool listIdentityEquals(List<MediaIdentity> left, List<MediaIdentity> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

class ManualVideoCollectionBatchMenu extends StatelessWidget {
  const ManualVideoCollectionBatchMenu({
    required this.items,
    this.currentCollectionId,
    super.key,
  });

  final List<MediaIdentity> items;
  final String? currentCollectionId;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return MenuAnchor(
      menuChildren: [
        if (currentCollectionId case final id?) ...[
          ManualVideoCollectionOrderMenuItem(
            collectionId: id,
            items: items,
            actionContext: context,
          ),
          ManualVideoCollectionRemoveMenuItem(
            collectionId: id,
            items: items,
            actionContext: context,
          ),
          const Divider(),
        ],
        ManualVideoCollectionAddMenuItem(
          items: items,
          currentCollectionId: currentCollectionId,
          actionContext: context,
        ),
      ],
      builder: (_, controller, _) => SizedBox(
        height: 30,
        child: TextButton(
          key: const ValueKey('manual-collection-batch-menu'),
          onPressed: items.isEmpty
              ? null
              : () =>
                    controller.isOpen ? controller.close() : controller.open(),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            textStyle: const TextStyle(fontSize: 13),
            foregroundColor: palette.text,
            backgroundColor: palette.control,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: const Text('集合'),
        ),
      ),
    );
  }
}
