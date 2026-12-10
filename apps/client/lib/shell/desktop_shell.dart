import 'package:flutter/material.dart';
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
import '../ui/widgets/source_icons.dart';
import '../ui/widgets/app_feedback.dart';
import 'destinations.dart';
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

  void _setSidebarVisible(bool visible) {
    if (_sidebarVisible == visible) return;
    setState(() => _sidebarVisible = visible);
    if (!visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSidebarFocusNode.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final uri = GoRouterState.of(context).uri;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: palette.page,
      body: SafeArea(
        child: Stack(
          children: [
            Row(
              children: [
                AnimatedSize(
                  duration: reduceMotion
                      ? Duration.zero
                      : DesignTokens.sidebarMotion,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft,
                  clipBehavior: Clip.hardEdge,
                  child: Visibility(
                    visible: _sidebarVisible,
                    maintainState: true,
                    maintainAnimation: true,
                    maintainSemantics: false,
                    child: SizedBox(
                      key: const ValueKey('desktop-sidebar'),
                      width: _sidebarWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [palette.sidebarTop, palette.sidebarBottom],
                          ),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: AppSidebarHoverRegion(
                            child: FocusTraversalGroup(
                              policy: ReadingOrderTraversalPolicy(),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: ListView(
                                      controller: _sidebarScrollController,
                                      key: const PageStorageKey<String>(
                                        'desktop-sidebar-scroll',
                                      ),
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        0,
                                        14,
                                        0,
                                      ),
                                      children: [
                                        _BrandHeader(
                                          onOpenFile: widget.onOpenFile,
                                          onOpenStream: widget.onOpenStream,
                                          onHideSidebar: () =>
                                              _setSidebarVisible(false),
                                        ),
                                        const AppSidebarSectionHeader('媒体库'),
                                        AppSidebarRow(
                                          key: const ValueKey('nav-首页'),
                                          label: appDestinations[0].label,
                                          leading: Icon(
                                            appDestinations[0].icon,
                                          ),
                                          selected: widget.selectedIndex == 0,
                                          onTap: () => widget.onSelected(0),
                                        ),
                                        const PublicVideoSidebar(),
                                        Consumer(
                                          builder: (context, ref, _) {
                                            final vault = ref
                                                .watch(vaultProvider)
                                                .asData
                                                ?.value;
                                            final privateSources = ref
                                                .watch(sidebarSourcesProvider)
                                                .value
                                                ?.where(
                                                  (source) =>
                                                      source.mediaType ==
                                                      SourceMediaType
                                                          .privateCollection,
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
                                                          (source) =>
                                                              source.id ==
                                                              sourceId,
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
                                              onTap: () =>
                                                  context.go(vaultPath),
                                            );
                                          },
                                        ),
                                        _MusicSidebarGroup(
                                          expanded: _musicExpanded,
                                          path: uri.path,
                                          onToggle: () => setState(
                                            () => _musicExpanded =
                                                !_musicExpanded,
                                          ),
                                        ),
                                        const EmbySidebar(),
                                        const SizedBox(height: 4),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const AppSidebarSectionHeader('管理'),
                                        for (
                                          var index = 1;
                                          index < appDestinations.length;
                                          index++
                                        )
                                          if (index != 2)
                                            AppSidebarRow(
                                              key: ValueKey(
                                                'nav-${appDestinations[index].label}',
                                              ),
                                              label:
                                                  appDestinations[index].label,
                                              leading: _destinationIcon(index),
                                              selected:
                                                  widget.selectedIndex ==
                                                      index &&
                                                  (index != 1 ||
                                                      uri.path == '/sources'),
                                              onTap: () =>
                                                  widget.onSelected(index),
                                            ),
                                      ],
                                    ),
                                  ),
                                  const SidebarStatusCard(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_sidebarVisible)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      key: const ValueKey('desktop-sidebar-resizer'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (details) =>
                          _resizeSidebar(details.delta.dx),
                      child: SizedBox(
                        width: 5,
                        child: Center(
                          child: VerticalDivider(
                            width: 1,
                            thickness: .8,
                            color: palette.border,
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(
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
              ],
            ),
            if (!_sidebarVisible)
              Positioned(
                left: 12,
                top: 12,
                child: Tooltip(
                  message: '显示侧边栏',
                  child: IconButton(
                    key: const ValueKey('sidebar-toggle-show'),
                    focusNode: _revealSidebarFocusNode,
                    onPressed: () => _setSidebarVisible(true),
                    icon: const Icon(Icons.view_sidebar_outlined, size: 19),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(36),
                      maximumSize: const Size.square(36),
                      foregroundColor: palette.secondary,
                      backgroundColor: palette.surface.withValues(alpha: .92),
                      side: BorderSide(
                        color: palette.border.withValues(alpha: .82),
                        width: .8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _destinationIcon(int index) => switch (appDestinations[index].label) {
    '仪表盘' => const SourceLineIcon(SourceGlyph.dashboard, size: 18),
    _ => Icon(appDestinations[index].icon),
  };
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

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.onOpenFile,
    required this.onOpenStream,
    required this.onHideSidebar,
  });

  final VoidCallback onOpenFile;
  final VoidCallback onOpenStream;
  final VoidCallback onHideSidebar;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 14),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            height: 38,
            child: Image.asset(
              'assets/branding/reelnest_logo.png',
              key: const ValueKey('reelnest-brand-logo'),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              semanticLabel: 'ReelNest',
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ReelNest',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.title,
                    fontSize: 16,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '家庭影音库',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.subtle,
                    fontSize: DesignTokens.caption,
                    height: 1.15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Tooltip(
            message: '隐藏侧边栏',
            child: IconButton(
              key: const ValueKey('sidebar-toggle-hide'),
              onPressed: onHideSidebar,
              icon: const Icon(Icons.view_sidebar_outlined, size: 18),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(34),
                maximumSize: const Size.square(34),
                padding: EdgeInsets.zero,
                foregroundColor: palette.secondary,
                backgroundColor: Colors.transparent,
                hoverColor: palette.hoverFill,
                focusColor: palette.hoverFill,
                side: BorderSide(color: palette.border.withValues(alpha: .72)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          TransientPlaybackMenuButton(
            onOpenFile: onOpenFile,
            onOpenStream: onOpenStream,
          ),
        ],
      ),
    );
  }
}
