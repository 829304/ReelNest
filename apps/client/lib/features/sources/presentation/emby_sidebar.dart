import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../music/application/emby_music_providers.dart';
import '../../../shell/sidebar_components.dart';
import '../../../ui/theme/app_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../application/emby_library_providers.dart';
import '../application/source_providers.dart';
import '../application/emby_providers.dart';
import '../domain/emby_library.dart';
import 'media_server_brand_mark.dart';
import 'source_alias_dialog.dart';

class EmbySidebar extends ConsumerStatefulWidget {
  const EmbySidebar({super.key});
  @override
  ConsumerState<EmbySidebar> createState() => _EmbySidebarState();
}

class _EmbySidebarState extends ConsumerState<EmbySidebar> {
  static const _key = 'library.collapsedEmbySources';
  Set<String> _collapsed = {};
  Set<String> _savedCollapsed = {};
  bool _ready = false;
  Future<void> _pendingSave = Future.value();
  int _toggleRevision = 0;
  @override
  void initState() {
    super.initState();
    ref
        .read(embyLibraryRepositoryProvider)
        .preference(_key)
        .then((value) {
          if (mounted) {
            setState(() {
              _collapsed = value == null
                  ? {}
                  : (jsonDecode(value) as List).cast<String>().toSet();
              _ready = true;
              _savedCollapsed = {..._collapsed};
            });
          }
        })
        .catchError((Object _) {
          if (mounted) setState(() => _ready = true);
        });
  }

  Future<void> _toggle(String id) async {
    final next = {..._collapsed};
    if (!next.remove(id)) next.add(id);
    final revision = ++_toggleRevision;
    setState(() => _collapsed = next);
    final repository = ref.read(embyLibraryRepositoryProvider);
    // Apply the interaction now; serialize persistence so rapid toggles cannot
    // leave an older value on disk after a newer one.
    final save = _pendingSave.then((_) async {
      await repository.savePreference(_key, jsonEncode(next.toList()));
      _savedCollapsed = next;
    });
    _pendingSave = save.catchError((Object _) {});
    try {
      await save;
    } catch (_) {
      if (mounted) {
        if (revision == _toggleRevision) {
          setState(() => _collapsed = {..._savedCollapsed});
        }
        showAppToast(context, '侧栏状态保存失败，请重试。', kind: AppFeedbackKind.error);
      }
    }
  }

  Future<void> _rename(MediaSource source) async {
    await showSourceAliasDialog(
      context,
      source: source,
      repository: ref.read(sourceRepositoryProvider),
    );
  }

  Future<void> _showSourceMenu(MediaSource source, Offset position) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: const [PopupMenuItem(value: 'rename', child: Text('重命名'))],
    );
    if (choice == 'rename' && mounted) await _rename(source);
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(sidebarSourcesProvider);
    return sources.when(
      skipLoadingOnReload: true,
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const Padding(
        padding: EdgeInsets.all(10),
        child: Text('媒体源读取失败', style: TextStyle(fontSize: 12)),
      ),
      data: (values) => Column(
        children: [
          for (final source in values.where((s) => s.kind.isRemoteVideoSource))
            _group(source),
        ],
      ),
    );
  }

  Widget _group(MediaSource source) {
    final catalog = ref.watch(embyBrowseCatalogProvider(source.id));
    final sections = ref.watch(embySidebarSectionsProvider(source.id));
    final music = ref.watch(embyMusicAvailableProvider(source.id));
    final expanded = !_collapsed.contains(source.id);
    final rows =
        <({String label, IconData icon, EmbyVideoDestination destination})>[];
    final selected = source.options.selectedEmbyLibraryIDs;
    final libraries =
        (catalog.value ?? [])
            .where(
              (view) =>
                  (selected.isEmpty || selected.contains(view.id)) &&
                  view.collectionType?.toLowerCase() != 'music' &&
                  view.collectionType?.toLowerCase() != 'photos',
            )
            .toList()
          ..sort((a, b) => libraryTitleCompare(a.name, b.name));
    {
      for (final section in EmbyVideoSection.values) {
        final destination = (
          sourceId: source.id,
          section: section,
          libraryId: null as String?,
        );
        if ((sections.value?.contains(section) ?? false) ||
            (section == EmbyVideoSection.videos && libraries.isNotEmpty)) {
          rows.add((
            label: section.label,
            icon: switch (section) {
              EmbyVideoSection.videos => Icons.live_tv,
              EmbyVideoSection.watchlist => Icons.bookmark_border,
              EmbyVideoSection.favorites => Icons.favorite_border,
            },
            destination: destination,
          ));
        }
      }
      for (final view in libraries) {
        rows.add((
          label: view.name,
          icon: Icons.video_library_outlined,
          destination: (
            sourceId: source.id,
            section: EmbyVideoSection.videos,
            libraryId: view.id,
          ),
        ));
      }
    }
    final uri = GoRouterState.of(context).uri;
    final sourceSelected =
        uri.pathSegments.length >= 2 &&
        uri.pathSegments[0] == 'sources' &&
        uri.pathSegments[1] == source.id;
    final musicSelected =
        sourceSelected &&
        uri.pathSegments.length == 3 &&
        uri.pathSegments[2] == 'music';
    final hasMusic = music.value == true;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          AppSidebarGroupHeader(
            label: source.name,
            expanded: expanded,
            count: catalog.hasValue && sections.hasValue
                ? rows.length + (hasMusic ? 1 : 0)
                : 0,
            leading: AppSidebarIconChip(
              active: sourceSelected,
              icon: Padding(
                padding: const EdgeInsets.all(3),
                child: MediaServerBrandMark(
                  key: ValueKey('${source.kind.name}-source-logo-${source.id}'),
                  kind: source.kind,
                ),
              ),
            ),
            onTap: _ready ? () => _toggle(source.id) : null,
            onContextMenu: (position) => _showSourceMenu(source, position),
          ),
          if (expanded) ...[
            if (sections.hasError || catalog.hasError || music.hasError)
              AppSidebarRow(
                key: ValueKey('emby-sidebar-retry-${source.id}'),
                label: '库目录读取失败，重试',
                indented: true,
                leading: const Icon(Icons.refresh_rounded),
                onTap: () {
                  ref.invalidate(embyBrowseCatalogProvider(source.id));
                  ref.invalidate(embySidebarSectionsProvider(source.id));
                  ref.invalidate(embyMusicAvailableProvider(source.id));
                },
              ),
            if (hasMusic)
              AppSidebarRow(
                key: ValueKey('emby-sidebar-${source.id}-music'),
                label: '音乐',
                indented: true,
                selected: musicSelected,
                leading: Icon(
                  Icons.music_note_outlined,
                  size: 18,
                  color: context.appPalette.secondary,
                ),
                onTap: () => context.go(
                  Uri(pathSegments: ['', 'sources', source.id, 'music'])
                      .toString(),
                ),
              ),
            for (final row in rows)
              _row(
                row.label,
                row.icon,
                row.destination,
                sourceSelected &&
                    uri.pathSegments.length == 2 &&
                    uri.queryParameters['library'] ==
                        row.destination.libraryId &&
                    (uri.queryParameters['section'] ?? 'videos') ==
                        row.destination.section.name,
              ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    String label,
    IconData icon,
    EmbyVideoDestination destination,
    bool selected,
  ) => AppSidebarRow(
    key: ValueKey(
      'emby-sidebar-${destination.sourceId}-${destination.section.name}-${destination.libraryId ?? 'all'}',
    ),
    label: label,
    indented: true,
    selected: selected,
    leading: Icon(icon, size: 18, color: context.appPalette.secondary),
    onTap: () => context.go(embyVideoLocation(destination)),
  );
}
