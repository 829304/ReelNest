import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../api/emby/emby_detail.dart';
import '../../../../domain/media_source.dart';
import '../../../../domain/playback_record.dart';
import '../../../../domain/video_library.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../sources/application/emby_providers.dart';
import '../../../sources/presentation/emby_detail_extras.dart';
import '../../domain/home_snapshot.dart';
import 'ios_home_navigation.dart';
import 'ios_home_widgets.dart';

/// iOS person page backed by the shared server person-works stream. Shows the
/// actor portrait/role and every indexed work that can be opened in-app.
class IosPersonPage extends ConsumerWidget {
  const IosPersonPage({
    required this.source,
    required this.person,
    required this.revision,
    super.key,
  });

  final MediaSource source;
  final EmbyPerson person;
  final int revision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = IosPalette.of(context);
    final key = (sourceId: source.id, personKey: person.key);
    final snapshot = ref.watch(embyPersonWorksProvider(key));
    final value = snapshot.value;
    final works = value?.items ?? const <IndexedMedia>[];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: iosStatusStyleFor(context),
      child: CupertinoPageScaffold(
        key: const ValueKey('ios-person-page'),
        backgroundColor: p.background,
        child: CustomScrollView(
          key: const PageStorageKey<String>('ios-person-scroll'),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  MediaQuery.paddingOf(context).top + 6,
                  20,
                  10,
                ),
                child: Row(
                  children: [
                    IosCircleIconButton(
                      key: const ValueKey('ios-person-back'),
                      icon: CupertinoIcons.chevron_back,
                      semanticLabel: '返回',
                      onPressed: () => Navigator.of(context).maybePop(),
                      backgroundColor: p.fill,
                      size: 36,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.title(p),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: IosCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: SizedBox.square(
                          dimension: 64,
                          child: person.imageId == null
                              ? ColoredBox(
                                  color: p.fill,
                                  child: Icon(
                                    CupertinoIcons.person_fill,
                                    size: 28,
                                    color: p.tertiaryLabel,
                                  ),
                                )
                              : EmbyDetailImage(
                                  sourceId: source.id,
                                  itemId: person.imageId!,
                                  width: 220,
                                  revision: revision,
                                  person: true,
                                ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(person.name, style: IosText.headline(p)),
                            if (person.role.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(person.role, style: IosText.footnote(p)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Text('库中作品', style: IosText.headline(p)),
              ),
            ),
            if (snapshot.hasError && value == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: IosNotice(
                    key: const ValueKey('ios-person-error'),
                    kind: IosNoticeKind.error,
                    message: '人物作品读取失败，请重试。',
                    actionLabel: '重试',
                    onAction: () =>
                        ref.invalidate(embyPersonWorksProvider(key)),
                  ),
                ),
              )
            else if (value == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 8),
                      const SizedBox(width: 10),
                      Text('正在读取人物作品…', style: IosText.footnote(p)),
                    ],
                  ),
                ),
              )
            else ...[
              if (value.warning != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: IosNotice(
                      kind: IosNoticeKind.warning,
                      message: value.warning!,
                      actionLabel: '重试',
                      onAction: () =>
                          ref.invalidate(embyPersonWorksProvider(key)),
                    ),
                  ),
                ),
              if (works.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: Text(
                      value.complete ? '当前媒体库范围内暂无此人物作品。' : '正在读取服务端人物作品…',
                      style: IosText.footnote(p),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    4,
                    20,
                    iosBottomContentPadding(context) + 12,
                  ),
                  sliver: SliverLayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 12.0;
                      final columns =
                          ((constraints.crossAxisExtent + gap) / 124)
                              .floor()
                              .clamp(2, 6);
                      final width =
                          (constraints.crossAxisExtent - gap * (columns - 1)) /
                          columns;
                      final scaler = MediaQuery.textScalerOf(context);
                      final textHeight =
                          scaler.scale(13.5) * 1.25 +
                          2 +
                          scaler.scale(11.5) * 1.25 +
                          10;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: gap,
                          mainAxisSpacing: 16,
                          mainAxisExtent: width * 1.5 + textHeight,
                        ),
                        itemCount: works.length,
                        itemBuilder: (context, index) {
                          final item = works[index];
                          final video = HomeVideo(
                            source: source,
                            entry: VideoLibraryEntry(
                              item: item,
                              record: PlaybackRecord(identity: item.identity),
                              createdAt: DateTime.fromMillisecondsSinceEpoch(
                                item.modified.millisecondsSinceEpoch,
                                isUtc: true,
                              ),
                            ),
                          );
                          return IosHomePosterCard(
                            key: ValueKey(
                              'ios-person-work-${item.identity.localId}',
                            ),
                            video: video,
                            width: width,
                            onTap: () => unawaited(
                              context.push(
                                iosWorkDetailLocation(video),
                                extra: video,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
