import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../application/public_video_library_providers.dart';
import '../application/source_providers.dart';
import 'local_media_detail_page.dart';

/// Guards the category detail route before exposing the shared detail page.
/// Source revisions put the route back into validation, so a removed, private,
/// remote or differently classified item cannot remain visible.
class PublicVideoDetailPage extends ConsumerWidget {
  const PublicVideoDetailPage({
    required this.category,
    required this.identity,
    super.key,
  });

  final PublicVideoCategory category;
  final MediaIdentity identity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (category: category, identity: identity);
    return ref
        .watch(publicVideoDetailAccessProvider(query))
        .when(
          loading: () => const Center(
            child: Text('正在读取…', key: ValueKey('public-video-detail-loading')),
          ),
          data: (_) => LocalMediaDetailPage(identity: identity),
          error: (error, _) => _PublicVideoRouteError(
            message: sourceErrorMessage(error),
            retry: () => ref.invalidate(publicVideoDetailAccessProvider(query)),
            fallbackLocation: '/library/${category.name}',
          ),
        );
  }
}

class InvalidPublicVideoRoutePage extends StatelessWidget {
  const InvalidPublicVideoRoutePage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _PublicVideoRouteError(message: '视频分类无效。', fallbackLocation: '/');
}

class _PublicVideoRouteError extends StatelessWidget {
  const _PublicVideoRouteError({
    required this.message,
    required this.fallbackLocation,
    this.retry,
  });

  final String message;
  final String fallbackLocation;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      key: const ValueKey('public-video-route-error'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            if (retry != null)
              OutlinedButton(onPressed: retry, child: const Text('重试')),
            TextButton(
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(fallbackLocation),
              child: const Text('返回'),
            ),
          ],
        ),
      ],
    ),
  );
}
