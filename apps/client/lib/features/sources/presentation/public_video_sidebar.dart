import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shell/sidebar_components.dart';
import '../../../ui/theme/app_palette.dart';
import '../../../ui/widgets/context_menu_shortcut.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../collections/application/manual_video_collection_providers.dart';
import '../../collections/presentation/manual_video_collection_cover.dart';
import '../../collections/presentation/manual_video_collection_editor.dart';
import '../../collections/application/smart_video_collection_providers.dart';
import '../../collections/presentation/smart_video_collection_editor.dart';
import '../../collections/presentation/video_collection_actions.dart';
import '../application/public_video_library_providers.dart';

/// Public local/URL video group from ContentView.visibleVideoSections.
/// Remote server libraries remain in their own source groups below it.
class PublicVideoSidebar extends ConsumerStatefulWidget {
  const PublicVideoSidebar({this.collectionsOnly = false, super.key});
  final bool collectionsOnly;

  @override
  ConsumerState<PublicVideoSidebar> createState() => _PublicVideoSidebarState();
}

class _PublicVideoSidebarState extends ConsumerState<PublicVideoSidebar> {
  bool _expanded = true;
  bool _manual = false, _smart = false;

  Future<void> _createSmart() async {
    final edit = await showSmartVideoCollectionEditor(context);
    if (edit == null || !mounted) return;
    await withCollectionFeedback(context, () async {
      final collection = await ref
          .read(smartVideoCollectionRepositoryProvider)
          .create(
            name: edit.name,
            mediaScope: edit.mediaScope,
            stateFilter: edit.stateFilter,
            recency: edit.recency,
            rules: edit.rules,
            showOnHome: edit.showOnHome,
          );
      if (mounted) context.go('/collections/smart/${collection.id}');
    });
  }

  Future<void> _create() async {
    final edit = await showManualVideoCollectionEditor(context);
    if (edit == null || !mounted) return;
    await withCollectionFeedback(context, () async {
      final collection = await ref
          .read(manualVideoCollectionRepositoryProvider)
          .create(name: edit.name, showOnHome: edit.showOnHome);
      if (mounted) context.go('/collections/manual/${collection.id}');
    });
  }

  Future<void> _smartMenu(
    SmartVideoCollection collection,
    Offset position,
    bool selected,
  ) => _collectionMenu(
    position,
    selected: selected,
    name: collection.name,
    editLabel: '编辑',
    homeLabel: collection.showOnHome ? '从首页移除' : '发布到首页',
    deleteLabel: '删除',
    confirmLabel: '删除智能集合',
    deleteMessage: '只会删除此智能规则，不会删除媒体文件、远程内容或播放记录。',
    edit: () => editSmartCollection(context, ref, collection),
    toggleHome: () => toggleSmartCollectionHome(ref, collection),
    delete: () =>
        ref.read(smartVideoCollectionRepositoryProvider).delete(collection.id),
  );

  Future<void> _menu(
    ManualVideoCollection collection,
    Offset position,
    bool selected,
  ) => _collectionMenu(
    position,
    selected: selected,
    name: collection.name,
    editLabel: '重命名集合',
    homeLabel: collection.showOnHome ? '取消首页展示' : '在首页展示',
    deleteLabel: '删除集合',
    confirmLabel: '删除集合',
    deleteMessage: '只会删除此整理集合，不会删除媒体文件、网络资源或播放记录。',
    edit: () => editManualCollection(context, ref, collection),
    toggleHome: () => toggleManualCollectionHome(ref, collection),
    delete: () =>
        ref.read(manualVideoCollectionRepositoryProvider).delete(collection.id),
  );

  Future<void> _collectionMenu(
    Offset position, {
    required bool selected,
    required String name,
    required String editLabel,
    required String homeLabel,
    required String deleteLabel,
    required String confirmLabel,
    required String deleteMessage,
    required Future<bool> Function() edit,
    required Future<void> Function() toggleHome,
    required Future<void> Function() delete,
  }) async {
    final action = await showMenu<String>(
      context: context,
      position: contextMenuPosition(context, position),
      requestFocus: true,
      items: [
        appContextItem(
          value: 'edit',
          label: editLabel,
          icon: Icons.edit_outlined,
        ),
        appContextItem(
          value: 'home',
          label: homeLabel,
          icon: Icons.home_outlined,
        ),
        const PopupMenuDivider(),
        appContextItem(
          value: 'delete',
          label: deleteLabel,
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
    );
    if (action == null || !mounted) return;
    await withCollectionFeedback(context, () async {
      switch (action) {
        case 'edit':
          await edit();
        case 'home':
          await toggleHome();
        case 'delete':
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (_) => AppConfirmationDialog(
              title: '删除“$name”？',
              message: deleteMessage,
              confirmLabel: confirmLabel,
              destructive: true,
            ),
          );
          if (confirmed != true || !mounted) return;
          await delete();
          if (selected && mounted) context.go('/');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final uri = GoRouterState.of(context).uri;
    if (!widget.collectionsOnly) {
      final categories = ref.watch(publicVideoCategoriesProvider);
      final values = categories.value ?? const <PublicVideoCategory>[];
      final active = uri.pathSegments.firstOrNull == 'library';
      return Column(
        children: [
          AppSidebarGroupHeader(
            key: const ValueKey('public-video-sidebar-header'),
            label: '视频',
            expanded: _expanded,
            count: values.length,
            leading: AppSidebarIconChip(
              active: active,
              icon: const Icon(Icons.play_arrow_rounded),
            ),
            onTap: () => setState(() => _expanded = !_expanded),
          ),
          if (_expanded) ...[
            if (categories.hasError)
              AppSidebarRow(
                key: const ValueKey('public-video-sidebar-retry'),
                label: '视频分类读取失败，重试',
                indented: true,
                leading: const Icon(Icons.refresh_rounded),
                onTap: () => ref.invalidate(publicVideoCategoriesProvider),
              )
            else if (categories.hasValue && values.isEmpty)
              AppSidebarRow(
                key: const ValueKey('public-video-sidebar-empty'),
                label: '暂无视频',
                indented: true,
                leading: const Icon(Icons.movie_outlined),
                onTap: null,
              )
            else
              for (final category in values)
                AppSidebarRow(
                  key: ValueKey('public-video-sidebar-${category.name}'),
                  label: category.label,
                  indented: true,
                  selected:
                      active &&
                      uri.pathSegments.elementAtOrNull(1) == category.name,
                  leading: IconTheme(
                    data: IconThemeData(
                      size: 18,
                      color: context.appPalette.secondary,
                    ),
                    child: _categoryIcon(
                      category,
                      selected:
                          active &&
                          uri.pathSegments.elementAtOrNull(1) == category.name,
                    ),
                  ),
                  onTap: () => context.go('/library/${category.name}'),
                ),
          ],
        ],
      );
    }
    final collections = ref.watch(manualVideoCollectionsProvider);
    final smartCollectionsValue = ref.watch(smartVideoCollectionsProvider);
    final previews = ref.watch(
      manualVideoCollectionPreviewsProvider((publishedOnly: false, limit: 1)),
    );
    final activeCollectionId =
        uri.pathSegments.elementAtOrNull(0) == 'collections' &&
            uri.pathSegments.elementAtOrNull(1) == 'manual'
        ? uri.pathSegments.elementAtOrNull(2)
        : null;
    final manualCollections =
        collections.value ?? const <ManualVideoCollection>[];
    final smartCollections =
        smartCollectionsValue.value ?? const <SmartVideoCollection>[];
    final activeSmartCollectionId =
        uri.pathSegments.elementAtOrNull(0) == 'collections' &&
            uri.pathSegments.elementAtOrNull(1) == 'smart'
        ? uri.pathSegments.elementAtOrNull(2)
        : null;
    return Column(
      children: [
        AppSidebarGroupHeader(
          label: '我的合集',
          leading: const Icon(Icons.layers_outlined),
          expanded: _manual,
          onTap: () => setState(() => _manual = !_manual),
        ),
        if (_manual) ...[
          for (final collection in manualCollections)
            AppSidebarRow(
              key: ValueKey('manual-collection-sidebar-${collection.id}'),
              label: collection.name,
              indented: true,
              selected: activeCollectionId == collection.id,
              leading: ManualVideoCollectionCover(
                items: previews.value?[collection.id] ?? const [],
                size: 22,
                radius: 6,
                maxTiles: 1,
                selected: activeCollectionId == collection.id,
              ),
              onTap: () => context.go('/collections/manual/${collection.id}'),
              onContextMenu: (position) => _menu(
                collection,
                position,
                activeCollectionId == collection.id,
              ),
            ),
          AppSidebarRow(
            key: const ValueKey('manual-collection-create'),
            label: '新建集合',
            indented: true,
            leading: const Icon(Icons.add_rounded, size: 18),
            onTap: _create,
          ),
        ],
        AppSidebarGroupHeader(
          label: '智能合集',
          leading: const Icon(Icons.auto_awesome_outlined),
          expanded: _smart,
          onTap: () => setState(() => _smart = !_smart),
        ),
        if (_smart) ...[
          if (smartCollectionsValue.hasError)
            AppSidebarRow(
              key: const ValueKey('smart-collection-sidebar-retry'),
              label: '智能集合读取失败，重试',
              indented: true,
              leading: const Icon(Icons.refresh_rounded, size: 18),
              onTap: () => ref.invalidate(smartVideoCollectionsProvider),
            )
          else
            for (final collection in smartCollections)
              AppSidebarRow(
                key: ValueKey('smart-collection-sidebar-${collection.id}'),
                label: collection.name,
                indented: true,
                selected: activeSmartCollectionId == collection.id,
                leading: const SmartVideoCollectionIcon(size: 22),
                onTap: () => context.go('/collections/smart/${collection.id}'),
                onContextMenu: (position) => _smartMenu(
                  collection,
                  position,
                  activeSmartCollectionId == collection.id,
                ),
              ),
          AppSidebarRow(
            key: const ValueKey('smart-collection-create'),
            label: '新建智能集合',
            indented: true,
            leading: const Icon(Icons.add_rounded, size: 18),
            onTap: _createSmart,
          ),
        ],
      ],
    );
  }
}

Widget _categoryIcon(PublicVideoCategory category, {required bool selected}) =>
    switch (category) {
      PublicVideoCategory.movies || PublicVideoCategory.documentaries =>
        const Icon(Icons.local_movies_outlined),
      PublicVideoCategory.tvShows => const Icon(Icons.tv_outlined),
      PublicVideoCategory.anime => const _SparklesTvIcon(),
      PublicVideoCategory.variety => const Icon(Icons.mic_none_rounded),
      PublicVideoCategory.homeVideos => _RecordingVideoIcon(selected: selected),
      PublicVideoCategory.other => const Icon(Icons.inventory_2_outlined),
    };

class _SparklesTvIcon extends StatelessWidget {
  const _SparklesTvIcon();

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      const Positioned.fill(child: Icon(Icons.tv_outlined, size: 17)),
      Positioned(
        right: -2,
        top: -3,
        child: Icon(
          Icons.auto_awesome_rounded,
          size: 8,
          color: IconTheme.of(context).color,
        ),
      ),
    ],
  );
}

class _RecordingVideoIcon extends StatelessWidget {
  const _RecordingVideoIcon({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(18),
    painter: _RecordingVideoPainter(
      IconTheme.of(context).color ?? Colors.grey,
      selected,
    ),
  );
}

class _RecordingVideoPainter extends CustomPainter {
  const _RecordingVideoPainter(this.color, this.selected);
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.05 : 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 5.2, 10.5, 7.7),
        const Radius.circular(1.8),
      ),
      paint,
    );
    final lens = Path()
      ..moveTo(12.8, 7.1)
      ..lineTo(16.2, 5.6)
      ..lineTo(16.2, 12.4)
      ..lineTo(12.8, 10.9)
      ..close();
    canvas.drawPath(lens, paint..color = color.withValues(alpha: .92));
    canvas.drawLine(
      const Offset(5, 14.9),
      const Offset(10.6, 14.9),
      Paint()
        ..color = color.withValues(alpha: .78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 1.9 : 1.55
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      const Rect.fromLTWH(4.1, 7.2, 2.1, 2.1),
      Paint()..color = color.withValues(alpha: .72),
    );
  }

  @override
  bool shouldRepaint(_RecordingVideoPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.selected != selected;
}
