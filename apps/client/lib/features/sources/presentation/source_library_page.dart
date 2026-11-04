import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/widgets/scroll_hover_scope.dart';
import '../../../ui/widgets/video_library_page_header.dart';
import '../../home/application/home_providers.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../playback/application/playback_providers.dart';
import '../application/emby_library_providers.dart';
import '../application/emby_providers.dart';
import '../application/local_library_providers.dart';
import '../application/public_video_library_providers.dart';
import '../application/source_providers.dart';
import '../application/url_video_providers.dart';
import '../domain/emby_library.dart';
import 'emby_detail_extras.dart';
import 'emby_library_selection_bar.dart';
import 'emby_video_library_page.dart';
import 'external_playback_actions.dart';
import 'local_media_artwork.dart';
import 'url_video_context_menu.dart';

/// Desktop translation of MediaLib's LibraryView for file and URL sources.
class SourceLibraryPage extends ConsumerStatefulWidget {
  const SourceLibraryPage({
    required this.sourceId,
    this.libraryId,
    this.section = EmbyVideoSection.videos,
    this.publicCategory,
    super.key,
  });

  const SourceLibraryPage.public({
    required PublicVideoCategory category,
    super.key,
  }) : sourceId = 'public-video',
       libraryId = null,
       section = EmbyVideoSection.videos,
       publicCategory = category;

  final String sourceId;
  final String? libraryId;
  final EmbyVideoSection section;
  final PublicVideoCategory? publicCategory;
  @override
  ConsumerState<SourceLibraryPage> createState() => _SourceLibraryPageState();
}

class _SourceLibraryPageState extends ConsumerState<SourceLibraryPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _selected = <MediaIdentity>{};
  Timer? _debounce;
  Future<void> _saving = Future.value();
  VideoLibrarySettings? _settings;
  String? _settingsError;
  int _generation = 0;
  bool _selectionMode = false, _batchBusy = false;

  EmbyVideoDestination get _destination => (
    sourceId: widget.sourceId,
    section: widget.section,
    libraryId: widget.publicCategory?.name ?? widget.libraryId,
  );

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  void _loadSettings() {
    final generation = ++_generation;
    final repository = ref.read(embyLibraryRepositoryProvider);
    _saving
        .then((_) => repository.settings(_destination))
        .then((settings) {
          if (mounted && generation == _generation) {
            setState(() {
              _settings = settings;
              _settingsError = null;
              _search.text = settings.search;
            });
          }
        })
        .catchError((Object error) {
          if (mounted && generation == _generation) {
            setState(() => _settingsError = sourceErrorMessage(error));
          }
        });
  }

  @override
  void didUpdateWidget(SourceLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId ||
        oldWidget.libraryId != widget.libraryId ||
        oldWidget.section != widget.section ||
        oldWidget.publicCategory != widget.publicCategory) {
      _debounce?.cancel();
      _search.clear();
      _settings = null;
      _settingsError = null;
      _selectionMode = false;
      _selected.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _loadSettings();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _change(VideoLibrarySettings value, {bool persist = true}) {
    setState(() => _settings = value);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (!persist) return;
    final repository = ref.read(embyLibraryRepositoryProvider),
        destination = _destination;
    _saving = _saving
        .then((_) => repository.saveSettings(destination, value))
        .catchError((Object _) {
          if (mounted) {
            showAppToast(context, '浏览设置保存失败，请重试。', kind: AppFeedbackKind.error);
          }
        });
  }

  void _commitSearch() {
    _debounce?.cancel();
    if (_settings case final settings?) {
      _change(settings.copyWith(search: _search.text.trim()), persist: false);
    }
  }

  Future<void> _batch(Future<String> Function(List<MediaIdentity>) work) async {
    if (_batchBusy || _selected.isEmpty) return;
    final generation = _generation;
    setState(() => _batchBusy = true);
    try {
      final message = await work(_selected.toList());
      if (mounted && generation == _generation) {
        showAppToast(context, message, kind: AppFeedbackKind.success);
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _batchBusy = false);
      }
    }
  }

  Future<List<MediaIdentity>> _descendants(List<MediaIdentity> ids) async {
    final repository = ref.read(sourceRepositoryProvider);
    final grouped = <String, List<String>>{};
    for (final id in ids) {
      grouped.putIfAbsent(id.sourceId, () => []).add(id.localId);
    }
    final selected = await Future.wait([
      for (final entry in grouped.entries)
        repository.indexedSelection(entry.key, entry.value, descendants: true),
    ]);
    return [
      for (final items in selected)
        for (final item in items) item.identity,
    ];
  }

  Future<void> _mark(bool watched, {bool clear = false}) => _batch((ids) async {
    final targets = await _descendants(ids),
        playback = ref.read(playbackRepositoryProvider);
    if (clear) {
      await playback.clearHistory(targets);
    } else {
      await playback.markWatched(targets, watched);
    }
    final sourceIds = targets.map((id) => id.sourceId).toSet();
    ref.read(sourceRepositoryProvider).traceChanged(sourceIds: sourceIds);
    ref.read(homePlaybackRevisionsProvider.notifier).refresh(sourceIds);
    return clear
        ? '播放记录已清除'
        : watched
        ? '已标记为已观看'
        : '已标记为未观看';
  });

  Future<void> _remove(Map<String, MediaSource> sources) async {
    final selectedSources = {
      for (final id in _selected) id.sourceId: ?sources[id.sourceId],
    };
    final containsUrl = selectedSources.values.any(
      (source) => source.kind == MediaSourceKind.url,
    );
    final containsFile = selectedSources.values.any(
      (source) => source.kind.isFileSource,
    );
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmationDialog(
        title: '移出所选 ${_selected.length} 个条目？',
        message: widget.publicCategory != null
            ? '仅从媒体库索引移除，不会删除本地文件或原始网络资源；重新扫描或重新添加后可能再次出现。'
            : containsUrl && containsFile
            ? 'URL 条目及其本地缓存会被移除；本地文件只从媒体库索引移除，不会删除磁盘文件。'
            : containsUrl
            ? '将删除所选 URL 条目及其本地缓存；不会影响原始网络资源。'
            : '仅从媒体库索引移除，不会删除磁盘上的文件；下次扫描可能重新入库。',
        confirmLabel: '移出媒体库',
        destructive: true,
      ),
    );
    if (confirm != true || !mounted) return;
    await _batch((ids) async {
      if (widget.publicCategory != null) {
        await ref
            .read(sourceRepositoryProvider)
            .removeIndexedItems(ids.toSet());
        if (mounted) {
          setState(() {
            _selected.clear();
            _selectionMode = false;
          });
        }
        return '已移出媒体库';
      }
      final urlIds = ids
          .where((id) => sources[id.sourceId]?.kind == MediaSourceKind.url)
          .toSet();
      final indexedIds = ids
          .where((id) => sources[id.sourceId]?.kind != MediaSourceKind.url)
          .toSet();
      if (urlIds.isNotEmpty) {
        await ref.read(urlVideoRepositoryProvider).remove(urlIds);
      }
      if (indexedIds.isNotEmpty) {
        await ref.read(sourceRepositoryProvider).removeIndexedItems(indexedIds);
      }
      if (mounted) {
        setState(() {
          _selected.clear();
          _selectionMode = false;
        });
      }
      return '已移出媒体库';
    });
  }

  void _scanPublic(
    Iterable<MediaSource> sources,
    PublicVideoCategory category,
  ) {
    final matching = publicVideoScanSources(sources, category);
    if (matching.isEmpty) {
      showAppToast(
        context,
        '当前${category.label}分类没有可扫描的媒体源。自动识别来源可在媒体源页面使用“扫描全部”。',
        kind: AppFeedbackKind.warning,
      );
      return;
    }
    unawaited(ref.read(sourceScansProvider.notifier).scanAll(matching));
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(sourcesProvider);
    final sourceById = {
      for (final source in sources.value ?? const <MediaSource>[])
        source.id: source,
    };
    final category = widget.publicCategory;
    final source = category == null ? sourceById[widget.sourceId] : null;
    if (category == null && source?.kind.isRemoteVideoSource == true) {
      return EmbyVideoLibraryPage(destination: _destination);
    }
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final settings = _settings;
    final readyForResults = category != null
        ? sources.hasValue
        : source != null;
    final results = settings == null || !readyForResults
        ? null
        : category != null
        ? ref.watch(
            publicVideoLibraryResultsProvider((
              category: category,
              settings: settings,
            )),
          )
        : ref.watch(
            localVideoLibraryResultsProvider((
              sourceId: widget.sourceId,
              settings: settings,
            )),
          );
    final entries = results?.value;
    final publicCategoryEntries = category == null
        ? null
        : ref.watch(publicVideoCategoryEntriesProvider(category));
    final optionEntries = publicCategoryEntries?.value ?? entries;
    final cachedIds = (ref.watch(embyCachedVideosProvider).value ?? const [])
        .where(
          (entry) =>
              category != null || entry.identity.sourceId == widget.sourceId,
        )
        .map((entry) => entry.identity)
        .toSet();
    final categoryHasCached =
        optionEntries?.any(
          (entry) => cachedIds.contains(entry.item.identity),
        ) ==
        true;
    final genres = optionEntries == null
        ? <String>[]
        : (optionEntries
              .expand((entry) => entry.item.remote?.genres ?? <String>[])
              .where((value) => value.trim().isNotEmpty)
              .toSet()
              .toList()
            ..sort(libraryTitleCompare));
    final sorts = VideoLibrarySort.values
        .where(
          (sort) => switch (sort) {
            VideoLibrarySort.runtime =>
              optionEntries?.any((e) => (e.item.remote?.durationMs ?? 0) > 0) ==
                  true,
            VideoLibrarySort.score =>
              optionEntries?.any((e) => e.score != null) == true,
            VideoLibrarySort.rating =>
              optionEntries?.any((e) => e.userRating != null) == true,
            _ => true,
          },
        )
        .toList();
    final allScans = ref.watch(sourceScansProvider);
    final scanSources = category == null
        ? <MediaSource>[?source]
        : publicVideoScanSources(sourceById.values, category);
    final scanStates = [
      for (final scanSource in scanSources) ?allScans[scanSource.id],
    ];
    final scanning = scanStates.any((state) => state.busy);
    final scanMessage = scanStates
        .where((state) => state.message != null)
        .map((state) => state.message!)
        .firstOrNull;
    final title = category?.label ?? source?.name ?? '媒体库';
    SliverPadding inset(Widget child, {double bottom = 16}) => SliverPadding(
      padding: EdgeInsets.fromLTRB(32, 16, 32, bottom),
      sliver: SliverToBoxAdapter(child: child),
    );

    return ColoredBox(
      color: palette.page,
      child: Stack(
        children: [
          FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: ScrollHoverScope(
              child: CustomScrollView(
                key: PageStorageKey<String>(
                  'source-library-${widget.sourceId}',
                ),
                controller: _scroll,
                slivers: [
                  inset(
                    _header(
                      title,
                      settings != null,
                      entries?.length ?? 0,
                      scanning,
                      category != null || source?.kind.isFileSource == true,
                      category == null
                          ? () => ref
                                .read(sourceScansProvider.notifier)
                                .scan(widget.sourceId)
                          : () => _scanPublic(sourceById.values, category),
                      palette,
                    ),
                  ),
                  if (settings != null && readyForResults)
                    inset(
                      _LibraryControlBar(
                        palette: palette,
                        filters: [
                          for (final filter in LibraryWatchFilter.values)
                            _LibraryFilterChip(
                              key: ValueKey(
                                'local-library-filter-${filter.name}',
                              ),
                              title: filter.label,
                              selected: settings.filter == filter,
                              palette: palette,
                              onPressed: () =>
                                  _change(settings.copyWith(filter: filter)),
                            ),
                        ],
                        trailing: [
                          if (((category != null && categoryHasCached) ||
                                  source?.kind == MediaSourceKind.url) &&
                              (cachedIds.isNotEmpty || settings.cachedOnly))
                            _LibraryFilterChip(
                              key: const ValueKey(
                                'local-library-filter-cached',
                              ),
                              title: '已缓存',
                              selected: settings.cachedOnly,
                              palette: palette,
                              onPressed: () => _change(
                                settings.copyWith(
                                  cachedOnly: !settings.cachedOnly,
                                ),
                                persist: false,
                              ),
                            ),
                          if (genres.isNotEmpty)
                            AppMenuControl<String>(
                              key: const ValueKey('local-library-genre-menu'),
                              value: settings.genre,
                              label: settings.genre.isEmpty
                                  ? '全部类型'
                                  : settings.genre,
                              values: ['', ...genres],
                              itemLabel: (value) =>
                                  value.isEmpty ? '全部类型' : value,
                              onSelected: (genre) =>
                                  _change(settings.copyWith(genre: genre)),
                            ),
                          AppMenuControl<VideoLibrarySort>(
                            key: const ValueKey('local-library-sort-menu'),
                            value: sorts.contains(settings.sort)
                                ? settings.sort
                                : VideoLibrarySort.title,
                            label:
                                '${settings.sort.label} · ${settings.reverse ? '倒序' : '正序'}',
                            values: sorts,
                            itemLabel: (value) => value.label,
                            onSelected: (sort) => _change(
                              settings.copyWith(
                                sort: sort,
                                reverse: sort == settings.sort
                                    ? !settings.reverse
                                    : false,
                              ),
                            ),
                          ),
                        ],
                      ),
                      bottom: 8,
                    ),
                  if (scanning || scanMessage != null)
                    inset(
                      Text(
                        scanning ? '正在扫描媒体库…' : scanMessage!,
                        style: TextStyle(color: palette.secondary),
                      ),
                      bottom: 8,
                    ),
                  ..._contentSlivers(
                    sources,
                    source,
                    settings,
                    results,
                    palette,
                    cachedIds,
                    sourceById,
                    title,
                  ),
                ],
              ),
            ),
          ),
          AnimatedPositioned(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            right: 22,
            bottom: _selectionMode ? 94 : 18,
            child: _scrollToTopButton(palette),
          ),
          if (_selectionMode && readyForResults)
            Positioned(
              left: 32,
              right: 32,
              bottom: 16,
              child: EmbyLibrarySelectionBar(
                count: _selected.length,
                allSelected:
                    entries?.isNotEmpty == true &&
                    entries!.every((e) => _selected.contains(e.item.identity)),
                busy: _batchBusy,
                onSelectAll: () => setState(() {
                  final visible =
                      entries?.map((entry) => entry.item.identity).toSet() ??
                      <MediaIdentity>{};
                  if (visible.isNotEmpty && visible.every(_selected.contains)) {
                    _selected.removeAll(visible);
                  } else {
                    _selected.addAll(visible);
                  }
                }),
                onWatched: _mark,
                onWatchlist: () => _batch((ids) async {
                  await ref
                      .read(videoPreferencesRepositoryProvider)
                      .setWatchlistMany(ids, true);
                  return '已加入想看';
                }),
                onRating: (rating) => _batch((ids) async {
                  await ref
                      .read(videoPreferencesRepositoryProvider)
                      .setRatingMany(ids, rating);
                  return rating == null ? '已清除评级' : '评级已更新';
                }),
                onClearHistory: () => _mark(false, clear: true),
                onRemove: () => _remove(sourceById),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(
    String title,
    bool ready,
    int count,
    bool scanning,
    bool showScan,
    VoidCallback onScan,
    SourceSheetPalette palette,
  ) {
    final search = TextField(
      key: const ValueKey('local-library-search'),
      controller: _search,
      enabled: ready,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: '搜索$title',
        isDense: true,
        prefixIcon: const Icon(Icons.search_rounded, size: 17),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清除搜索',
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () {
                  _search.clear();
                  _commitSearch();
                  setState(() {});
                },
              ),
        filled: true,
        fillColor: palette.control,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: palette.border),
        ),
      ),
      onChanged: (_) {
        setState(() {});
        _debounce?.cancel();
        if (!_search.value.composing.isCollapsed) return;
        _debounce = Timer(const Duration(milliseconds: 220), _commitSearch);
      },
      onSubmitted: (_) => _commitSearch(),
    );
    return VideoLibraryPageHeader(
      title: title,
      subtitle: '浏览、筛选和管理当前内容 · $count 项',
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 226, child: search),
          if (showScan) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('local-library-scan'),
              onPressed: scanning ? null : onScan,
              icon: scanning
                  ? const SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 17),
              label: Text(scanning ? '扫描中' : '扫描'),
            ),
          ],
          const SizedBox(width: 10),
          OutlinedButton.icon(
            key: const ValueKey('local-library-select'),
            onPressed: _batchBusy
                ? null
                : () => setState(() {
                    _selectionMode = !_selectionMode;
                    if (!_selectionMode) _selected.clear();
                  }),
            icon: Icon(
              _selectionMode
                  ? Icons.check_circle_rounded
                  : Icons.check_circle_outline_rounded,
              size: 17,
            ),
            label: Text(_selectionMode ? '完成' : '选择'),
          ),
        ],
      ),
    );
  }

  List<Widget> _contentSlivers(
    AsyncValue<List<MediaSource>> sources,
    MediaSource? source,
    VideoLibrarySettings? settings,
    AsyncValue<List<VideoLibraryEntry>>? results,
    SourceSheetPalette palette,
    Set<MediaIdentity> cachedIds,
    Map<String, MediaSource> sourceById,
    String pageTitle,
  ) {
    final publicCategory = widget.publicCategory;
    Widget status({
      required Key key,
      required IconData icon,
      required String title,
      required String message,
      String? action,
      VoidCallback? retry,
    }) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 28),
      sliver: SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: key,
          palette: palette,
          icon: icon,
          title: title,
          message: message,
          actionLabel: action,
          onAction: retry,
        ),
      ),
    );
    Widget loading(String title) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 28),
      sliver: SliverToBoxAdapter(
        child: LibraryLoadingPanel(
          key: const ValueKey('source-library-loading'),
          palette: palette,
          title: title,
        ),
      ),
    );
    if (sources.hasError && (source == null || publicCategory != null)) {
      return [
        status(
          key: const ValueKey('source-library-source-error'),
          icon: Icons.folder_off_outlined,
          title: '无法读取媒体源',
          message: sourceErrorMessage(sources.error!),
          action: '重试',
          retry: () => ref.invalidate(sourcesProvider),
        ),
      ];
    }
    if (publicCategory == null &&
        !sources.isLoading &&
        sources.hasValue &&
        source == null) {
      return [
        status(
          key: const ValueKey('source-library-removed'),
          icon: Icons.folder_off_outlined,
          title: '此媒体源已移除。',
          message: '可以返回媒体源管理，选择其他来源或重新添加。',
        ),
      ];
    }
    if ((publicCategory == null && source == null) ||
        settings == null ||
        results == null) {
      if (_settingsError != null) {
        return [
          status(
            key: const ValueKey('source-library-settings-error'),
            icon: Icons.error_outline_rounded,
            title: _settingsError!,
            message: '浏览设置未能读取，媒体索引本身仍然保留。',
            action: '重试',
            retry: _loadSettings,
          ),
        ];
      }
      return [loading('正在载入$pageTitle')];
    }
    return results.when(
      skipLoadingOnReload: true,
      skipError: true,
      loading: () => [loading('正在载入$pageTitle')],
      error: (error, _) => [
        status(
          key: const ValueKey('source-library-error'),
          icon: Icons.error_outline_rounded,
          title: '无法载入$pageTitle',
          message: sourceErrorMessage(error),
          action: '重试',
          retry: () {
            if (publicCategory == null) {
              ref.invalidate(localVideoLibraryResultsProvider);
            } else {
              ref.invalidate(
                publicVideoCategoryEntriesProvider(publicCategory),
              );
              ref.invalidate(publicVideoLibraryResultsProvider);
            }
          },
        ),
      ],
      data: (entries) {
        if (entries.isEmpty) {
          return [
            status(
              key: const ValueKey('source-library-empty'),
              icon: settings.search.isNotEmpty
                  ? Icons.search_off_rounded
                  : Icons.movie_creation_outlined,
              title: settings.search.isNotEmpty ? '没有匹配的内容' : '暂无$pageTitle',
              message: settings.search.isNotEmpty
                  ? '尝试缩短关键词，或清除部分筛选条件。'
                  : publicCategory == null
                  ? '没有可显示的媒体。请检查来源或重新扫描。'
                  : '接入媒体源并完成扫描后，内容会自动归入此页。',
            ),
          ];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(32, 8, 32, _selectionMode ? 130 : 28),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final columns = ((constraints.crossAxisExtent + 20) / 170)
                    .floor()
                    .clamp(1, 100);
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 20,
                    mainAxisSpacing: 30,
                    childAspectRatio: 2 / 3,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (itemContext, index) {
                    final entry = entries[index];
                    final itemSource =
                        sourceById[entry.item.identity.sourceId] ?? source;
                    if (itemSource == null) return const SizedBox.shrink();
                    final card = LocalMediaCard(
                      key: ValueKey(entry.item.identity),
                      source: itemSource,
                      item: entry.item,
                      progress: entry.progress,
                      rating: entry.score,
                      badges: [
                        if (cachedIds.contains(entry.item.identity)) '已缓存',
                        if (entry.watchlist) '想看',
                        if (entry.favorite) '喜欢',
                        if (entry.watched(.9)) '已看',
                        if (entry.item.year != null) '${entry.item.year}',
                      ],
                      selectionMode: _selectionMode,
                      selected: _selected.contains(entry.item.identity),
                      onOpen: () async {
                        final id = entry.item.identity;
                        if (_selectionMode) {
                          setState(() {
                            if (!_selected.remove(id)) _selected.add(id);
                          });
                          return;
                        }
                        await openIndexedDetail(
                          context,
                          id,
                          routeName: publicCategory == null
                              ? 'local-media-detail'
                              : 'public-media-detail',
                          additionalPathParameters: publicCategory == null
                              ? const {}
                              : {'category': publicCategory.name},
                        );
                        if (itemContext.mounted) {
                          await Scrollable.ensureVisible(
                            itemContext,
                            alignment: .5,
                            duration:
                                MediaQuery.disableAnimationsOf(itemContext)
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                    );
                    return Align(
                      alignment: Alignment.topCenter,
                      child: AspectRatio(
                        aspectRatio: entry.item.type == 'music' ? 1 : 2 / 3,
                        child: itemSource.kind == MediaSourceKind.url
                            ? UrlVideoContextMenu(item: entry.item, child: card)
                            : LocalVideoContextMenu(
                                item: entry.item,
                                child: card,
                              ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ];
      },
    );
  }

  Widget _scrollToTopButton(SourceSheetPalette palette) => Material(
    key: const ValueKey('source-library-scroll-to-top'),
    color: palette.card.withValues(alpha: .94),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(19),
      side: BorderSide(color: palette.border, width: .8),
    ),
    clipBehavior: Clip.antiAlias,
    child: IconButton(
      tooltip: '返回顶部',
      onPressed: () {
        if (!_scroll.hasClients) return;
        _scroll.animateTo(
          0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      },
      icon: Icon(Icons.arrow_upward_rounded, size: 18, color: palette.menuText),
      constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      padding: EdgeInsets.zero,
    ),
  );
}

/// Mirrors AppState.scanLocalSources: remote servers and URL rows are never
/// rescanned from a public category; an automatic file source participates in
/// every category because its indexed items are classified individually.
List<MediaSource> publicVideoScanSources(
  Iterable<MediaSource> sources,
  PublicVideoCategory category,
) => [
  for (final source in sources)
    if (source.kind.isFileSource &&
        (source.mediaType == category.mediaType ||
            source.mediaType == SourceMediaType.auto))
      source,
];

class _LibraryControlBar extends StatelessWidget {
  const _LibraryControlBar({
    required this.palette,
    required this.filters,
    required this.trailing,
  });
  final SourceSheetPalette palette;
  final List<Widget> filters, trailing;
  @override
  Widget build(BuildContext context) {
    final group = Container(
      key: const ValueKey('local-library-watch-filters'),
      padding: const EdgeInsets.all(5),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: palette.control,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border, width: .8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children:
            filters
                .expand((control) => [control, const SizedBox(width: 7)])
                .toList()
              ..removeLast(),
      ),
    );
    final tail = Wrap(
      spacing: 7,
      runSpacing: 7,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: trailing,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border, width: .8),
      ),
      child: LayoutBuilder(
        builder: (_, constraints) => constraints.maxWidth >= 720
            ? Row(
                children: [
                  group,
                  const SizedBox(width: 18),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: tail),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    key: const ValueKey('local-library-filter-scroll'),
                    scrollDirection: Axis.horizontal,
                    child: group,
                  ),
                  if (trailing.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Align(alignment: Alignment.centerRight, child: tail),
                  ],
                ],
              ),
      ),
    );
  }
}

class _LibraryFilterChip extends StatelessWidget {
  const _LibraryFilterChip({
    required this.title,
    required this.selected,
    required this.onPressed,
    required this.palette,
    super.key,
  });
  final String title;
  final bool selected;
  final VoidCallback onPressed;
  final SourceSheetPalette palette;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? palette.activePill : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 28,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? palette.activePillText
                      : palette.idlePillText,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
