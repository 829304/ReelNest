import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/presentation/local_media_detail_page.dart';
import '../application/smart_video_collection_providers.dart';

class SmartVideoCollectionDetailPage extends ConsumerWidget {
  const SmartVideoCollectionDetailPage({
    required this.collectionId,
    required this.identity,
    super.key,
  });

  final String collectionId;
  final MediaIdentity identity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (collectionId: collectionId, identity: identity);
    return ref
        .watch(smartVideoCollectionEntryAccessProvider(query))
        .when(
          loading: () => const Center(
            child: Text(
              '正在读取…',
              key: ValueKey('smart-collection-detail-loading'),
            ),
          ),
          data: (_) => LocalMediaDetailPage(identity: identity),
          error: (error, _) => Center(
            child: Column(
              key: const ValueKey('smart-collection-route-error'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(sourceErrorMessage(error), textAlign: TextAlign.center),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => ref.invalidate(
                        smartVideoCollectionEntryAccessProvider(query),
                      ),
                      child: const Text('重试'),
                    ),
                    TextButton(
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go('/collections/smart/$collectionId'),
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
  }
}
