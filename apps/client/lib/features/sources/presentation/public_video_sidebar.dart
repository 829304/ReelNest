import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shell/sidebar_components.dart';
import '../../../ui/theme/app_palette.dart';
import '../application/public_video_library_providers.dart';

/// Public local/URL video group from ContentView.visibleVideoSections.
/// Remote server libraries remain in their own source groups below it.
class PublicVideoSidebar extends ConsumerStatefulWidget {
  const PublicVideoSidebar({super.key});

  @override
  ConsumerState<PublicVideoSidebar> createState() => _PublicVideoSidebarState();
}

class _PublicVideoSidebarState extends ConsumerState<PublicVideoSidebar> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(publicVideoCategoriesProvider);
    final uri = GoRouterState.of(context).uri;
    final active = uri.pathSegments.firstOrNull == 'library';
    final values = categories.value ?? const <PublicVideoCategory>[];
    return Column(
      children: [
        AppSidebarGroupHeader(
          key: const ValueKey('public-video-sidebar-header'),
          label: '视频',
          expanded: _expanded,
          count: categories.hasValue ? values.length : 0,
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
