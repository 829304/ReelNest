import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/source_media_type.dart';
import '../features/playback/presentation/transient_playback_controls.dart';
import '../features/music/application/music_providers.dart';
import '../features/music/application/emby_music_providers.dart';
import '../features/music/domain/music_library.dart';
import '../features/music/presentation/music_mini_player_bar.dart';
import '../features/sources/application/source_providers.dart';
import '../features/sources/presentation/emby_sidebar.dart';
import '../features/sources/presentation/public_video_sidebar.dart';
import '../features/vault/application/vault_controller.dart';
import '../features/vault/presentation/vault_page.dart';
import '../ui/theme/app_palette.dart';
import '../ui/theme/design_tokens.dart';
import '../features/home/domain/home_snapshot.dart';
import '../ui/widgets/app_feedback.dart';
import 'desktop_toolbar.dart';
import 'sidebar_components.dart';
import 'sidebar_status_card.dart';

class DesktopShell extends StatefulWidget {
  const DesktopShell({
    required this.selectedIndex,
    required this.onSelected,
    required this.onOpenFile,
    required this.onOpenStream,
    required this.child,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onOpenFile;
  final VoidCallback onOpenStream;
  final Widget child;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  double _sidebarWidth = DesignTokens.sidebarIdealWidth;
  bool _sidebarVisible = true;
  final FocusNode _revealSidebarFocusNode = FocusNode(
    debugLabel: 'reveal-sidebar',
  );
  final ScrollController _sidebarScrollController = ScrollController();
  bool _musicExpanded = true;

  @override
  void dispose() {
    _revealSidebarFocusNode.dispose();
    _searchFocus.dispose();
    _sidebarScrollController.dispose();
    super.dispose();
  }

  void _resizeSidebar(double delta) {
    setState(() {
      _sidebarWidth = (_sidebarWidth + delta)
          .clamp(DesignTokens.sidebarMinWidth, DesignTokens.sidebarMaxWidth)
          .toDouble();
    });
  }

  final _searchFocus = FocusNode(debugLabel: 'desktop-search');
  Uri? _openedAt;
  bool _more = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _layout(context, constraints.maxWidth),
  );

  Widget _layout(BuildContext context, double width) {
    final palette = context.appPalette;
    final uri = GoRouterState.of(context).uri;
    final narrow = width <= DesignTokens.sidebarBreakpoint;
    if (!narrow || _openedAt != uri) _openedAt = null;
    final visible = narrow ? _openedAt != null : _sidebarVisible;
    void toggle() {
      setState(() {
        if (narrow) {
          _openedAt = visible ? null : uri;
        } else {
          _sidebarVisible = !visible;
        }
      });
      _revealSidebarFocusNode.requestFocus();
    }

    Widget nav(
      String label,
      IconData icon,
      String path, {
      int? branch,
      String? key,
    }) {
      final selected = uri.toString() == path;
      void open() {
        if (branch != null) {
          widget.onSelected(branch);
        } else {
          context.go(path);
        }
      }

      return AppSidebarRow(
        key: ValueKey('nav-${key ?? label}'),
        label: label,
        leading: Icon(icon),
        selected: selected,
        onTap: open,
      );
    }

    final links = [
      ('最近', Icons.history, HomeCollection.recentlyPlayed),
      ('收藏', Icons.favorite_border, HomeCollection.favorites),
      ('想看', Icons.bookmark_outline, HomeCollection.watchlist),
    ];
    String global(HomeCollection c) =>
        '/home/collection/${c.name}?scope=global';
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(
        'assets/branding/reelnest_logo.png',
        width: 38,
        height: 38,
        key: const ValueKey('reelnest-brand-logo'),
        semanticLabel: 'ReelNest',
      ),
    );
    final sidebar = ColoredBox(
      color: palette.sidebarTop,
      child: AppSidebarHoverRegion(
        child: FocusTraversalGroup(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: const PageStorageKey<String>('desktop-sidebar-scroll'),
                  controller: _sidebarScrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 24, 0, 24),
                      child: Row(
                        children: [
                          logo,
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'ReelNest',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 20,
                                letterSpacing: -.7,
                                color: palette.title,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    nav('首页', Icons.home_outlined, '/', branch: 0),
                    for (final item in links)
                      nav(item.$1, item.$2, global(item.$3)),
                    const AppSidebarSectionHeader('媒体库'),
                    const EmbySidebar(),
                    const AppSidebarSectionHeader('合集'),
                    const PublicVideoSidebar(collectionsOnly: true),
                    AppSidebarGroupHeader(
                      label: '更多',
                      leading: const Icon(Icons.more_horiz),
                      expanded: _more,
                      onTap: () => setState(() => _more = !_more),
                    ),
                    if (_more) ...[
                      const PublicVideoSidebar(),
                      _MusicSidebarGroup(
                        expanded: _musicExpanded,
                        path: uri.path,
                        onToggle: () =>
                            setState(() => _musicExpanded = !_musicExpanded),
                      ),
                    ],
                    Consumer(
                      builder: (context, ref, _) {
                        final vault = ref.watch(vaultProvider).asData?.value;
                        final privateSources = ref
                            .watch(sidebarSourcesProvider)
                            .value
                            ?.where(
                              (source) =>
                                  source.mediaType ==
                                  SourceMediaType.privateCollection,
                            );
                        final path = uri.pathSegments;
                        final sourceId =
                            path.length >= 2 &&
                                path.first == 'sources' &&
                                path[1] != 'vault'
                            ? path[1]
                            : null;
                        final selected =
                            uri.path == vaultPath ||
                            (sourceId != null &&
                                privateSources?.any(
                                      (source) => source.id == sourceId,
                                    ) ==
                                    true);
                        return AppSidebarRow(
                          key: const ValueKey('nav-保险库'),
                          label: vault?.name ?? '保险库',
                          leading: Icon(
                            vault?.unlocked == true
                                ? Icons.lock_open
                                : Icons.lock_outline,
                          ),
                          selected: selected,
                          onTap: () => context.go(vaultPath),
                        );
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    nav(
                      '来源管理',
                      Icons.dns_outlined,
                      '/sources',
                      branch: 1,
                      key: '媒体源',
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: nav(
                            '任务中心',
                            Icons.fact_check_outlined,
                            '/health/tasks',
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('nav-仪表盘'),
                          tooltip: '仪表盘',
                          icon: const Icon(Icons.dashboard_outlined, size: 18),
                          isSelected: uri.path == '/health',
                          onPressed: () => widget.onSelected(3),
                        ),
                      ],
                    ),
                    nav('设置', Icons.settings_outlined, '/settings', branch: 4),
                  ],
                ),
              ),
              const SidebarStatusCard(),
            ],
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _searchFocus.requestFocus,
        if (narrow && visible)
          const SingleActivator(LogicalKeyboardKey.escape): toggle,
      },
      child: Scaffold(
        backgroundColor: palette.page,
        body: SafeArea(
          child: Row(
            children: [
              AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : DesignTokens.sidebarMotion,
                alignment: Alignment.centerLeft,
                curve: Curves.easeOutCubic,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Visibility(
                      visible: visible,
                      maintainState: true,
                      child: SizedBox(
                        key: const ValueKey('desktop-sidebar'),
                        width: _sidebarWidth,
                        child: sidebar,
                      ),
                    ),
                    if (!visible)
                      Container(
                        key: const ValueKey('desktop-rail'),
                        width: DesignTokens.sidebarRail,
                        color: palette.sidebarTop,
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          children: [
                            Center(child: logo),
                            const SizedBox(height: 22),
                            IconButton(
                              key: const ValueKey('nav-首页'),
                              tooltip: '首页',
                              isSelected: uri.path == '/',
                              onPressed: () => widget.onSelected(0),
                              icon: const Icon(Icons.home_outlined),
                            ),
                            for (final item in links)
                              IconButton(
                                tooltip: item.$1,
                                onPressed: () => context.go(global(item.$3)),
                                icon: Icon(item.$2),
                              ),
                            IconButton(
                              tooltip: '展开媒体库',
                              onPressed: toggle,
                              icon: const Icon(Icons.video_library_outlined),
                            ),
                            IconButton(
                              key: const ValueKey('nav-媒体源'),
                              tooltip: '来源管理',
                              onPressed: () => widget.onSelected(1),
                              icon: const Icon(Icons.dns_outlined),
                            ),
                            IconButton(
                              key: const ValueKey('nav-任务中心'),
                              tooltip: '任务中心',
                              onPressed: () => context.go('/health/tasks'),
                              icon: const Icon(Icons.fact_check_outlined),
                            ),
                            IconButton(
                              key: const ValueKey('nav-仪表盘'),
                              tooltip: '仪表盘',
                              onPressed: () => widget.onSelected(3),
                              icon: const Icon(Icons.dashboard_outlined),
                            ),
                            IconButton(
                              key: const ValueKey('nav-设置'),
                              tooltip: '设置',
                              onPressed: () => widget.onSelected(4),
                              icon: const Icon(Icons.settings_outlined),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              MouseRegion(
                cursor: visible
                    ? SystemMouseCursors.resizeColumn
                    : MouseCursor.defer,
                child: GestureDetector(
                  key: const ValueKey('desktop-sidebar-resizer'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: visible
                      ? (d) => _resizeSidebar(d.delta.dx)
                      : null,
                  child: VerticalDivider(
                    width: visible ? 5 : 1,
                    thickness: .8,
                    color: palette.border,
                  ),
                ),
              ),
              Expanded(
                child: DesktopToolbar(
                  searchFocus: _searchFocus,
                  toggle: IconButton(
                    key: ValueKey(
                      visible ? 'sidebar-toggle-hide' : 'sidebar-toggle-show',
                    ),
                    tooltip: visible ? '收起侧边栏' : '显示侧边栏',
                    focusNode: _revealSidebarFocusNode,
                    onPressed: toggle,
                    icon: const Icon(Icons.view_sidebar_outlined, size: 19),
                  ),
                  menu: TransientPlaybackMenuButton(
                    onOpenFile: widget.onOpenFile,
                    onOpenStream: widget.onOpenStream,
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AppFloatingNoticeHost(
                          child: ColoredBox(
                            color: palette.page,
                            child: widget.child,
                          ),
                        ),
                      ),
                      const Positioned(
                        left: 24,
                        right: 24,
                        bottom: 18,
                        child: MusicMiniPlayerBar(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MusicSidebarGroup extends ConsumerWidget {
  const _MusicSidebarGroup({
    required this.expanded,
    required this.path,
    required this.onToggle,
  });

  final bool expanded;
  final String path;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sidebarSourcesProvider).value;
    final tracks = ref.watch(musicLibraryProvider).asData?.value.tracks;
    final hasMusic =
        tracks?.isNotEmpty == true ||
        sources?.any(
              (source) =>
                  source.kind.isDirectorySource &&
                  (source.mediaType == SourceMediaType.music ||
                      (source.kind.isFileSource &&
                          source.mediaType == SourceMediaType.auto)),
            ) ==
            true;
    final hasRemoteMusic = (sources ?? [])
        .where((source) => source.kind.isRemoteVideoSource)
        .map((source) => ref.watch(embyMusicAvailableProvider(source.id)).value)
        .contains(true);
    if (!hasMusic && !hasRemoteMusic && path != '/music/playlists') {
      return const SizedBox.shrink();
    }
    final active = path == '/music' || path.startsWith('/music/');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSidebarGroupHeader(
          label: '音乐',
          leading: AppSidebarIconChip(
            active: active,
            icon: const Icon(Icons.music_note_rounded),
          ),
          expanded: expanded,
          onTap: onToggle,
        ),
        if (expanded && hasMusic)
          for (final section in MusicLibrarySection.values)
            AppSidebarRow(
              key: ValueKey('nav-music-${section.name}'),
              label: section.label,
              indented: true,
              leading: Icon(switch (section) {
                MusicLibrarySection.songs => Icons.music_note_outlined,
                MusicLibrarySection.albums => Icons.album_outlined,
                MusicLibrarySection.artists => Icons.people_outline_rounded,
                MusicLibrarySection.recent => Icons.history_rounded,
              }),
              selected:
                  path == '/music/${section.name}' ||
                  (section == MusicLibrarySection.songs && path == '/music'),
              onTap: () => context.go('/music/${section.name}'),
            ),
        if (expanded)
          AppSidebarRow(
            key: const ValueKey('nav-music-playlists'),
            label: '歌单',
            indented: true,
            leading: const Icon(Icons.queue_music_rounded),
            selected: path == '/music/playlists',
            onTap: () => context.go('/music/playlists'),
          ),
      ],
    );
  }
}
