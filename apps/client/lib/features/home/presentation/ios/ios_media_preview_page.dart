import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../recent/application/ios_recent_providers.dart';
import '../../../sources/data/artwork_image_pipeline.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../domain/home_snapshot.dart';
import 'ios_home_widgets.dart';

/// Shown when the media route is opened without a valid in-memory item, for
/// example from an unsupported deep link before the detail data layer exists.
class IosMediaPreviewInvalidPage extends StatelessWidget {
  const IosMediaPreviewInvalidPage({super.key});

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
                      Text('媒体地址无效', style: IosText.title(p)),
                      const SizedBox(height: 8),
                      Text(
                        '请从首页重新选择要查看的内容。',
                        textAlign: TextAlign.center,
                        style: IosText.subhead(p),
                      ),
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

/// Navigation target for home cards while the full iOS detail page is built.
///
/// It reserves the final route and shows the item summary so home cards are
/// navigable during staged development; detail sections and playback arrive in
/// the following batches.
class IosMediaPreviewPage extends ConsumerStatefulWidget {
  const IosMediaPreviewPage({required this.video, super.key});

  final HomeVideo video;

  @override
  ConsumerState<IosMediaPreviewPage> createState() =>
      _IosMediaPreviewPageState();
}

class _IosMediaPreviewPageState extends ConsumerState<IosMediaPreviewPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(iosRecentBrowsingProvider.notifier).record(widget.video);
    });
  }

  Future<void> _showPlaybackPending(BuildContext context) async {
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('播放页尚未接入'),
        content: const Text('首页展示与详情入口已完成，iOS 播放页将在后续批次实现。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final p = IosPalette.of(context);
    final item = video.item;
    final overview = item.overview?.trim();
    final genres = item.remote?.genres.isNotEmpty == true
        ? item.remote!.genres
        : video.genres;
    final rating = video.providerRating;
    final meta = [
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
      if (item.year != null) '${item.year}',
      if (genres.isNotEmpty) genres.take(3).join(' / '),
    ].where((part) => part.isNotEmpty).join('  ·  ');

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: IosPageScaffold(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 360 + MediaQuery.paddingOf(context).top,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LocalMediaArtwork(
                          source: video.source,
                          item: item,
                          backdrop: true,
                          minimumDecodeWidth: homeBackdropDecodeWidth,
                          placeholder: IosHomeArtworkPlaceholder(
                            video: video,
                            landscape: true,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, .55, 1],
                              colors: [
                                Colors.black.withValues(alpha: .45),
                                Colors.transparent,
                                p.background,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    iosBottomContentPadding(context) + 20,
                  ),
                  sliver: SliverList.list(
                    children: [
                      Text(
                        item.title,
                        style: IosText.largeTitle(p).copyWith(fontSize: 28),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(meta, style: IosText.subhead(p)),
                      ],
                      if (overview?.isNotEmpty == true) ...[
                        const SizedBox(height: 14),
                        Text(overview!, style: IosText.body(p)),
                      ],
                      const SizedBox(height: 18),
                      IosNotice(message: '完整详情页与 iOS 播放页将在后续批次接入。'),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: IosPrimaryButton(
                              key: const ValueKey('ios-preview-play'),
                              label: '播放',
                              icon: CupertinoIcons.play_fill,
                              onPressed: () => _showPlaybackPending(context),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              left: 14,
              child: IosGlassIconButton(
                key: const ValueKey('ios-preview-back'),
                icon: CupertinoIcons.chevron_back,
                semanticLabel: '返回',
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
                foregroundColor: Colors.white,
                tint: const Color(0x4D000000),
                borderColor: const Color(0x40FFFFFF),
                size: 40,
                iconSize: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
