import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../recent/application/ios_recent_providers.dart';
import '../../application/ios_detail_providers.dart';
import '../../domain/home_snapshot.dart';
import 'ios_movie_detail_page.dart';
import 'ios_series_detail_page.dart';

/// Shown when the media route is missing its route payload or the parent work
/// of an episode cannot be resolved.
class IosMediaPreviewInvalidPage extends StatelessWidget {
  const IosMediaPreviewInvalidPage({
    this.title = '媒体地址无效',
    this.message = '请从首页重新选择要查看的内容。',
    this.onRetry,
    super.key,
  });

  final String title, message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return IosPageScaffold(
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: IosCircleIconButton(
                  key: const ValueKey('ios-detail-back'),
                  icon: CupertinoIcons.chevron_back,
                  semanticLabel: '返回',
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/'),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.exclamationmark_triangle,
                        size: 36,
                        color: p.warning,
                      ),
                      const SizedBox(height: 14),
                      Text(title, style: IosText.title(p)),
                      const SizedBox(height: 8),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: IosText.subhead(p),
                      ),
                      if (onRetry != null) ...[
                        const SizedBox(height: 18),
                        CupertinoButton(
                          key: const ValueKey('ios-detail-unavailable-retry'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 9,
                          ),
                          color: p.card,
                          onPressed: onRetry,
                          child: Text('重试', style: IosText.footnote(p)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Single route entry for movies and series works.
///
/// Episodes never render their own detail page. An episode payload resolves
/// its parent work and passes the episode/season as the initial selection of
/// that work's detail page.
class IosMediaDetailPage extends ConsumerStatefulWidget {
  const IosMediaDetailPage({
    required this.video,
    this.initialSeasonNumber,
    this.initialEpisodeId,
    super.key,
  });

  final HomeVideo video;
  final int? initialSeasonNumber;
  final String? initialEpisodeId;

  @override
  ConsumerState<IosMediaDetailPage> createState() => _IosMediaDetailPageState();
}

class _IosMediaDetailPageState extends ConsumerState<IosMediaDetailPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(iosRecentBrowsingProvider.notifier).record(widget.video);
    });
  }

  bool _isSeries(IndexedMedia root) =>
      root.isSeries || root.type == 'tvShow' || root.type == 'episode';

  String _message(Object? error) {
    final fallback = '该剧集所属的作品不可用。';
    if (error is SourceFailure) return error.message;
    final text = error?.toString() ?? '';
    if (text.startsWith('SourceFailure: ')) {
      return text.substring('SourceFailure: '.length);
    }
    return text.isEmpty ? fallback : text;
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final rootAsync = ref.watch(iosDetailRootProvider(video));
    final resolution = rootAsync.value;
    if (rootAsync.isLoading && resolution == null) {
      return const IosPageScaffold(
        child: Center(child: IosLoadingState(label: '正在读取作品信息…')),
      );
    }
    if (rootAsync.hasError && resolution == null) {
      return IosMediaPreviewInvalidPage(
        title: '作品信息读取失败',
        message: _message(rootAsync.error),
        onRetry: () => ref.invalidate(iosDetailRootProvider(video)),
      );
    }
    final root = resolution?.root;
    if (root == null) {
      return IosMediaPreviewInvalidPage(
        title: '所属作品不可用',
        message: _message(resolution?.error),
        onRetry: () => ref.invalidate(iosDetailRootProvider(video)),
      );
    }
    if (_isSeries(root)) {
      return IosSeriesDetailPage(
        key: ValueKey('ios-series-detail-${root.identity.localId}'),
        video: video,
        root: root,
        initialSeasonNumber: widget.initialSeasonNumber,
        initialEpisodeId: widget.initialEpisodeId,
      );
    }
    return IosMovieDetailPage(video: video, root: root);
  }
}
