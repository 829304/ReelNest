import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/ios_detail_artwork_providers.dart';
import '../../../home/application/ios_home_providers.dart';
import '../../../home/domain/home_snapshot.dart';
import '../../../home/presentation/ios/ios_home_navigation.dart';
import '../../../ratings/presentation/ios_ratings_settings.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/ios/ios_source_actions.dart';
import '../../../updates/application/update_provider.dart';
import '../../application/appearance_controller.dart';
import 'ios_playback_settings_page.dart';

/// 我的 tab (iOS settings subset): appearance, remote server management entry
/// and about.
/// Desktop-only settings (music output, automatic scan, local covers, TMDB,
/// Trakt, vault, health, backup, external player, updates) stay hidden.
class IosSettingsPage extends ConsumerWidget {
  const IosSettingsPage({super.key});

  void _openCollection(
    BuildContext context,
    WidgetRef ref,
    HomeCollection collection,
    String title,
  ) {
    final source = ref.read(iosActiveSourceProvider);
    if (source == null) {
      showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('尚未连接媒体服务器'),
          content: const Text('添加并同步远程媒体服务器后，才能查看收藏与想看列表。'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('好'),
            ),
          ],
        ),
      );
      return;
    }
    context.push(
      iosCollectionLocation(
        sourceId: source.id,
        collection: collection,
        title: title,
      ),
      extra: IosCollectionArgs(sourceName: source.name),
    );
  }

  Future<void> _clearArtworkCache(BuildContext context, WidgetRef ref) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('清除图片缓存？'),
        content: const Text('将删除本机缓存的远程海报与背景图；不会影响播放记录与媒体库。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('ios-cache-clear-confirm'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final removed = await ref.read(iosClearArtworkCacheProvider)();
    if (!context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('图片缓存已清除'),
        content: Text('已删除 $removed 个缓存文件。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = IosPalette.of(context);
    final mode = ref.watch(appearanceProvider);
    final version = ref.watch(appVersionProvider).value?.display;
    final serverCount =
        (ref.watch(sourcesProvider).value ?? const <MediaSource>[])
            .where((source) => source.kind.isRemoteVideoSource)
            .length;
    final activeSource = ref.watch(iosActiveSourceProvider);
    final sectionDecoration = BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: p.separator.withValues(alpha: .6), width: .6),
    );
    return IosPageScaffold(
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-settings-scroll'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          const SliverToBoxAdapter(
            child: IosLargeTitleHeader(
              title: '我的',
              subtitle: '外观、播放、评分、媒体服务器与关于',
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            sliver: SliverList.list(
              children: [
                CupertinoListSection.insetGrouped(
                  backgroundColor: p.background,
                  decoration: sectionDecoration,
                  separatorColor: p.separator.withValues(alpha: .6),
                  header: Text('外观', style: IosText.caption(p)),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('界面外观', style: IosText.callout(p)),
                          const SizedBox(height: 2),
                          Text(switch (mode) {
                            ThemeMode.system => '跟随系统浅色或深色外观',
                            ThemeMode.light => '始终使用浅色外观',
                            ThemeMode.dark => '始终使用深色外观',
                          }, style: IosText.footnote(p)),
                          const SizedBox(height: 12),
                          _IosAppearanceSelector(
                            value: mode,
                            onChanged: (value) => ref
                                .read(appearanceProvider.notifier)
                                .setMode(value),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  backgroundColor: p.background,
                  decoration: sectionDecoration,
                  separatorColor: p.separator.withValues(alpha: .6),
                  header: Text('播放', style: IosText.caption(p)),
                  children: [
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-playback'),
                      leading: Icon(
                        CupertinoIcons.play_circle_fill,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('播放设置', style: IosText.callout(p)),
                      subtitle: Text(
                        '播放行为、音频与字幕默认值',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () =>
                          Navigator.of(context, rootNavigator: true).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => const IosPlaybackSettingsPage(),
                            ),
                          ),
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  backgroundColor: p.background,
                  decoration: sectionDecoration,
                  separatorColor: p.separator.withValues(alpha: .6),
                  header: Text('媒体库', style: IosText.caption(p)),
                  children: [
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-servers'),
                      leading: Icon(
                        CupertinoIcons.rectangle_stack_fill,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('媒体服务器', style: IosText.callout(p)),
                      subtitle: Text(
                        serverCount == 0 ? '尚未添加' : '$serverCount 个已连接',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () => context.go('/sources'),
                    ),
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-add-server'),
                      leading: Icon(
                        CupertinoIcons.add_circled,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('添加媒体服务器', style: IosText.callout(p)),
                      subtitle: Text(
                        'Emby、Jellyfin 与 Plex',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () => showIosAddServerFlow(context),
                    ),
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-favorites'),
                      leading: Icon(
                        CupertinoIcons.heart_fill,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('收藏', style: IosText.callout(p)),
                      subtitle: Text(
                        activeSource == null
                            ? '尚未选择媒体服务器'
                            : '${activeSource.name} 中标记喜欢的内容',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () => _openCollection(
                        context,
                        ref,
                        HomeCollection.favorites,
                        '收藏',
                      ),
                    ),
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-watchlist'),
                      leading: Icon(
                        CupertinoIcons.bookmark_fill,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('想看', style: IosText.callout(p)),
                      subtitle: Text(
                        activeSource == null
                            ? '尚未选择媒体服务器'
                            : '${activeSource.name} 中想看的影片',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () => _openCollection(
                        context,
                        ref,
                        HomeCollection.watchlist,
                        '想看',
                      ),
                    ),
                  ],
                ),
                IosRatingsSettingsSection(decoration: sectionDecoration),
                CupertinoListSection.insetGrouped(
                  backgroundColor: p.background,
                  decoration: sectionDecoration,
                  separatorColor: p.separator.withValues(alpha: .6),
                  header: Text('存储', style: IosText.caption(p)),
                  children: [
                    CupertinoListTile(
                      key: const ValueKey('ios-settings-clear-artwork-cache'),
                      leading: Icon(
                        CupertinoIcons.photo_on_rectangle,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('清除图片缓存', style: IosText.callout(p)),
                      subtitle: Text(
                        '删除本机缓存的远程海报与背景图',
                        style: IosText.footnote(p),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: p.tertiaryLabel,
                      ),
                      onTap: () => unawaited(_clearArtworkCache(context, ref)),
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  backgroundColor: p.background,
                  decoration: sectionDecoration,
                  separatorColor: p.separator.withValues(alpha: .6),
                  header: Text('关于', style: IosText.caption(p)),
                  children: [
                    CupertinoListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.asset(
                          'assets/branding/reelnest_logo.png',
                          width: 32,
                          height: 32,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                      ),
                      title: Text('ReelNest', style: IosText.callout(p)),
                      subtitle: Text(
                        '映栖 · iOS 远程视频版',
                        style: IosText.footnote(p),
                      ),
                      trailing: Text(
                        version == null ? '版本 —' : '版本 $version',
                        style: IosText.footnote(p),
                      ),
                    ),
                    CupertinoListTile(
                      leading: Icon(
                        CupertinoIcons.info_circle,
                        size: 22,
                        color: p.accent,
                      ),
                      title: Text('支持范围', style: IosText.callout(p)),
                      subtitle: Text(
                        '仅远程视频来源（Emby、Jellyfin、Plex）',
                        style: IosText.footnote(p),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                  child: Text(
                    '本地文件夹、URL、FTP、音乐与照片不在 iOS 提供。',
                    style: IosText.caption(p),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IosAppearanceSelector extends StatelessWidget {
  const _IosAppearanceSelector({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final option in const [
            (mode: ThemeMode.system, label: '跟随系统'),
            (mode: ThemeMode.light, label: '浅色'),
            (mode: ThemeMode.dark, label: '深色'),
          ])
            Expanded(
              child: _IosAppearanceSegment(
                key: ValueKey('ios-appearance-${option.mode.name}'),
                label: option.label,
                selected: value == option.mode,
                onTap: () => onChanged(option.mode),
              ),
            ),
        ],
      ),
    );
  }
}

class _IosAppearanceSegment extends StatelessWidget {
  const _IosAppearanceSegment({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.card : const Color(0x00000000),
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: p.shadow.withValues(alpha: .12),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                IosText.footnote(
                  p,
                  color: selected ? p.label : p.secondaryLabel,
                ).copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
          ),
        ),
      ),
    );
  }
}
