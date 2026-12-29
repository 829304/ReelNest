import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../api/remote_media_models.dart';
import '../../../../domain/media.dart';
import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/ios_detail_providers.dart';
import '../../../home/domain/home_snapshot.dart';
import '../../../home/presentation/ios/ios_detail_rating_sheet.dart';
import '../../../home/presentation/ios/ios_home_navigation.dart';
import '../../../home/presentation/ios/ios_home_widgets.dart';
import '../../application/emby_library_providers.dart';
import '../../application/emby_providers.dart';
import '../../application/source_providers.dart';
import '../../data/artwork_image_pipeline.dart';
import '../../data/emby_library_repository.dart';
import '../../domain/emby_library.dart';
import '../local_media_artwork.dart';

EmbyVideoDestination _libraryDestination(String sourceId, String? libraryId) =>
    (
      sourceId: sourceId,
      section: EmbyVideoSection.videos,
      libraryId: libraryId,
    );

enum _IosBatchAction { watched, unwatched, rate, clearHistory }

/// Full library browse page reached from home category cards/rows and
/// “查看全部”. It is not a tab: source/library management stays in 媒体库.
class IosMediaBrowsePage extends ConsumerStatefulWidget {
  const IosMediaBrowsePage({
    required this.sourceId,
    this.initialLibraryId,
    this.title,
    this.initialFilter,
    this.initialSort,
    this.initialGenre,
    super.key,
  });

  final String sourceId;
  final String? initialLibraryId;
  final String? title;
  final LibraryWatchFilter? initialFilter;
  final VideoLibrarySort? initialSort;
  final String? initialGenre;

  @override
  ConsumerState<IosMediaBrowsePage> createState() => _IosMediaBrowsePageState();
}

class _IosMediaBrowsePageState extends ConsumerState<IosMediaBrowsePage> {
  final _searchController = TextEditingController();
  final _scroll = ScrollController();
  Timer? _searchDebounce;
  Future<void> _saveQueue = Future.value();

  String? _libraryId;
  VideoLibrarySettings? _settings;
  int _settingsGeneration = 0;
  bool _loadingSettings = false;
  String? _settingsNotice;
  bool _listView = false;
  bool _selectionMode = false;
  final Set<MediaIdentity> _selected = {};
  bool _batchBusy = false;
  String? _batchNotice;
  bool _batchNoticeError = false;
  ScanCancellation? _batchCancel;
  int _batchProcessed = 0;
  int _batchTotal = 0;

  @override
  void initState() {
    super.initState();
    _libraryId = widget.initialLibraryId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadSettings(applyInitial: true));
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  VideoLibrarySettings _applyInitial(VideoLibrarySettings settings) {
    var value = settings;
    if (widget.initialFilter case final filter?) {
      value = value.copyWith(filter: filter);
    }
    if (widget.initialGenre case final genre?) {
      value = value.copyWith(genre: genre);
    }
    if (widget.initialSort case final sort?) {
      value = value.copyWith(sort: sort, reverse: false);
    }
    return value;
  }

  Future<void> _loadSettings({required bool applyInitial}) async {
    final generation = ++_settingsGeneration;
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _settings = null;
      _loadingSettings = true;
      _settingsNotice = null;
      _selectionMode = false;
      _selected.clear();
    });
    try {
      final loaded = await ref
          .read(embyLibraryRepositoryProvider)
          .settings(_libraryDestination(widget.sourceId, _libraryId));
      if (!mounted || generation != _settingsGeneration) return;
      setState(() {
        _settings = applyInitial ? _applyInitial(loaded) : loaded;
        _loadingSettings = false;
      });
    } catch (_) {
      if (!mounted || generation != _settingsGeneration) return;
      setState(() {
        _settings = applyInitial
            ? _applyInitial(const VideoLibrarySettings())
            : const VideoLibrarySettings();
        _loadingSettings = false;
        _settingsNotice = '浏览设置读取失败，已使用默认排序与筛选。';
      });
    }
  }

  void _selectLibrary(String? libraryId) {
    if (libraryId == _libraryId || _settings == null) return;
    _libraryId = libraryId;
    unawaited(_loadSettings(applyInitial: false));
  }

  void _changeSettings(
    VideoLibrarySettings Function(VideoLibrarySettings current) change, {
    bool persist = true,
  }) {
    final current = _settings;
    if (current == null) return;
    final next = change(current);
    setState(() {
      _settings = next;
      _settingsNotice = null;
      _selectionMode = false;
      _selected.clear();
    });
    if (persist) {
      _persistSettings(_libraryDestination(widget.sourceId, _libraryId), next);
    }
  }

  void _persistSettings(
    EmbyVideoDestination destination,
    VideoLibrarySettings value,
  ) {
    final repository = ref.read(embyLibraryRepositoryProvider);
    _saveQueue = _saveQueue
        .then((_) => repository.saveSettings(destination, value))
        .catchError((Object _) {
          if (mounted) {
            setState(() {
              _settingsNotice = '浏览设置保存失败，重试后将再次保存。';
            });
          }
        });
  }

  void _commitSearch(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    final current = _settings;
    if (current == null || current.search == query) return;
    _changeSettings(
      (settings) => settings.copyWith(search: query),
      persist: false,
    );
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 220),
      () => _commitSearch(value),
    );
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _changeSettings(
      (settings) => settings.copyWith(
        filter: LibraryWatchFilter.all,
        genre: '',
        search: '',
      ),
    );
  }

  Future<void> _refresh(MediaSource source) async {
    if (_selectionMode || _selected.isNotEmpty) {
      setState(() {
        _selectionMode = false;
        _selected.clear();
      });
    }
    await ref.read(sourceScansProvider.notifier).scan(source.id);
    if (!mounted) return;
    ref.invalidate(embyBrowseCatalogProvider(source.id));
    ref.invalidate(embyVideoContentProvider(source.id));
    ref.invalidate(embyVideoSnapshotProvider(source.id));
    ref.invalidate(embyCachedVideosProvider);
    try {
      await ref.read(embyVideoSnapshotProvider(source.id).future);
    } catch (_) {
      // The visible results state carries the failure and retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final remoteAsync = ref.watch(sourcesProvider);
    final source = remoteAsync.value
        ?.where(
          (value) =>
              value.id == widget.sourceId && value.kind.isRemoteVideoSource,
        )
        .firstOrNull;
    final catalogAsync = source == null
        ? null
        : ref.watch(embyBrowseCatalogProvider(source.id));
    final snapshotAsync = source == null
        ? null
        : ref.watch(embyVideoSnapshotProvider(source.id));
    final snapshot = snapshotAsync?.value;
    final selectedLibraries =
        source?.options.selectedEmbyLibraryIDs.toSet() ?? const <String>{};
    final catalogLibraries =
        catalogAsync?.value ?? snapshot?.libraries ?? const <EmbyLibrary>[];
    final libraries = catalogLibraries
        .where(
          (library) =>
              library.collectionType?.toLowerCase() != 'music' &&
              (selectedLibraries.isEmpty ||
                  selectedLibraries.contains(library.id)),
        )
        .toList(growable: false);
    final libraryName = _libraryId == null
        ? null
        : [
            ...libraries,
            ...?snapshot?.libraries,
          ].where((library) => library.id == _libraryId).firstOrNull?.name;
    final useInitialTitle =
        widget.title != null && _libraryId == widget.initialLibraryId;
    final title = useInitialTitle
        ? widget.title!
        : libraryName ?? widget.title ?? '媒体库';
    final subtitle = source?.name ?? '媒体库浏览';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: iosStatusStyleFor(context),
      child: CupertinoPageScaffold(
        backgroundColor: p.background,
        child: CustomScrollView(
          key: const PageStorageKey<String>('ios-browse-scroll'),
          controller: _scroll,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            if (source != null)
              CupertinoSliverRefreshControl(
                onRefresh: () => _refresh(source),
                refreshIndicatorExtent: 52,
              ),
            SliverToBoxAdapter(child: _header(context, p, title, subtitle)),
            if (source != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: CupertinoSearchTextField(
                    key: const ValueKey('ios-library-search-field'),
                    controller: _searchController,
                    enabled: _settings != null,
                    placeholder: '搜索片名、演员或题材',
                    style: IosText.body(p),
                    placeholderStyle: IosText.body(p, color: p.tertiaryLabel),
                    backgroundColor: p.fill,
                    borderRadius: BorderRadius.circular(14),
                    itemColor: p.secondaryLabel,
                    cursorColor: p.accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 11,
                    ),
                    autocorrect: false,
                    onChanged: _onSearchChanged,
                    onSubmitted: _commitSearch,
                  ),
                ),
              ),
            ..._buildBody(
              context,
              remoteAsync,
              source,
              libraries,
              snapshotAsync,
              snapshot,
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    IosPalette p,
    String title,
    String subtitle,
  ) {
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, top + 6, 20, 12),
      child: Row(
        children: [
          IosCircleIconButton(
            key: const ValueKey('ios-browse-back'),
            icon: CupertinoIcons.chevron_back,
            semanticLabel: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            backgroundColor: p.fill,
            size: 36,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.title(p),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.footnote(p),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    AsyncValue<List<MediaSource>> remoteAsync,
    MediaSource? source,
    List<EmbyLibrary> libraries,
    AsyncValue<EmbyVideoSnapshot>? snapshotAsync,
    EmbyVideoSnapshot? snapshot,
  ) {
    if (remoteAsync.isLoading && !remoteAsync.hasValue) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: IosLoadingState(label: '正在读取媒体服务器…'),
        ),
      ];
    }
    if (remoteAsync.hasError && !remoteAsync.hasValue) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: IosNotice(
                kind: IosNoticeKind.error,
                message: sourceErrorMessage(remoteAsync.error!),
                actionLabel: '重试',
                onAction: () {
                  ref.invalidate(sourcesProvider);
                  ref.invalidate(sourceReachabilityProvider);
                },
              ),
            ),
          ),
        ),
      ];
    }
    if (source == null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: iosBottomContentPadding(context),
              ),
              child: IosEmptyState(
                icon: CupertinoIcons.folder,
                title: '此媒体服务器已移除',
                message: '请返回首页重新选择媒体来源。',
                actionLabel: '返回',
                actionIcon: CupertinoIcons.chevron_back,
                onAction: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ),
      ];
    }

    final scan =
        ref.watch(sourceScansProvider)[source.id] ?? const SourceScanState();
    final slivers = <Widget>[
      if (libraries.length > 1)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: SizedBox(
              height: 34,
              child: ListView.separated(
                key: const PageStorageKey<String>('ios-library-scopes'),
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: libraries.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  if (index == 0) {
                    return _IosScopeChip(
                      key: const ValueKey('ios-library-scope-all'),
                      label: '全部',
                      selected: _libraryId == null,
                      onTap: () => _selectLibrary(null),
                    );
                  }
                  final library = libraries[index - 1];
                  return _IosScopeChip(
                    key: ValueKey('ios-library-scope-${library.id}'),
                    label: library.name,
                    selected: library.id == _libraryId,
                    onTap: () => _selectLibrary(library.id),
                  );
                },
              ),
            ),
          ),
        ),
      if (snapshotAsync?.hasError == true && snapshot == null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: sourceErrorMessage(snapshotAsync!.error!),
              actionLabel: '重试',
              onAction: () => unawaited(_refresh(source)),
            ),
          ),
        ),
      if (scan.busy)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: IosNotice(
              kind: IosNoticeKind.info,
              message:
                  scan.message ??
                  (scan.queued
                      ? '等待同步媒体库…'
                      : scan.progress.processedFiles > 0
                      ? '正在同步媒体库：已读取 ${scan.progress.processedFiles} 个媒体条目'
                      : '正在同步媒体库…'),
            ),
          ),
        )
      else if (scan.failed)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: scan.message ?? '媒体库同步失败，请检查服务器连接。',
              actionLabel: '重试',
              onAction: () => unawaited(
                ref.read(sourceScansProvider.notifier).scan(source.id),
              ),
            ),
          ),
        ),
      if (_settingsNotice != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: IosNotice(
              kind: IosNoticeKind.warning,
              message: _settingsNotice!,
              actionLabel: '知道了',
              onAction: () => setState(() => _settingsNotice = null),
            ),
          ),
        ),
      if (_batchNotice != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: IosNotice(
              key: const ValueKey('ios-library-batch-feedback'),
              kind: _batchNoticeError
                  ? IosNoticeKind.error
                  : IosNoticeKind.info,
              message: _batchNotice!,
              actionLabel: '知道了',
              onAction: () => setState(() => _batchNotice = null),
            ),
          ),
        ),
    ];

    if (_loadingSettings || _settings == null) {
      slivers.add(
        const SliverToBoxAdapter(child: IosLoadingState(label: '正在载入媒体库浏览设置…')),
      );
      return slivers;
    }

    final settings = _settings!;
    final destination = _libraryDestination(source.id, _libraryId);
    final librariesLoaded = libraries.isNotEmpty;
    if (_libraryId != null &&
        snapshot != null &&
        ((librariesLoaded && !libraries.any((l) => l.id == _libraryId)) ||
            !snapshot.libraries.any((l) => l.id == _libraryId))) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: IosEmptyState(
              icon: CupertinoIcons.folder,
              title: '此媒体库已移除或未在同步范围内',
              message: '返回“全部”或重新选择需要同步的媒体库。',
              actionLabel: '查看全部',
              actionIcon: CupertinoIcons.rectangle_stack,
              onAction: () => _selectLibrary(null),
            ),
          ),
        ),
      );
      return slivers;
    }

    final scoped = snapshot?.scope(destination) ?? const <VideoLibraryEntry>[];
    final genres =
        {for (final entry in scoped) ...entry.genres}
            .where((genre) => genre.trim().isNotEmpty)
            .toList()
          ..sort(libraryTitleCompare);
    final availableSorts = VideoLibrarySort.values
        .where(
          (mode) => switch (mode) {
            VideoLibrarySort.runtime => scoped.any(
              (entry) => (entry.item.remote?.durationMs ?? 0) > 0,
            ),
            VideoLibrarySort.score => scoped.any(
              (entry) => entry.item.remote?.rating != null,
            ),
            VideoLibrarySort.rating => scoped.any(
              (entry) => entry.userRating != null,
            ),
            _ => true,
          },
        )
        .toList(growable: false);
    final sorts = [
      ...availableSorts,
      if (!availableSorts.contains(settings.sort)) settings.sort,
    ];
    if (genres.isNotEmpty &&
        settings.genre.isNotEmpty &&
        !genres.contains(settings.genre)) {
      // A stale genre from another library should not hide all results.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _changeSettings((value) => value.copyWith(genre: ''));
        }
      });
    }

    slivers.add(
      SliverToBoxAdapter(
        child: _IosLibraryToolbar(
          settings: settings,
          genres: genres,
          listView: _listView,
          selectionMode: _selectionMode,
          onFilter: () => unawaited(_showFilterSheet(settings, genres)),
          onSort: () => unawaited(_showSortSheet(settings, sorts)),
          onGenre: genres.isEmpty
              ? null
              : () => unawaited(_showGenreSheet(settings, genres)),
          onToggleLayout: () => setState(() => _listView = !_listView),
          onToggleSelection: _toggleSelectionMode,
        ),
      ),
    );

    final results = ref.watch(
      embyVideoResultsProvider((destination: destination, settings: settings)),
    );
    final entries = results.value;
    if (results.hasError && entries == null) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: sourceErrorMessage(results.error!),
              actionLabel: '重试',
              onAction: () => unawaited(_refresh(source)),
            ),
          ),
        ),
      );
      return slivers;
    }
    if (entries == null) {
      slivers.add(
        SliverToBoxAdapter(
          child: IosLoadingState(
            label: settings.search.isNotEmpty ? '正在搜索当前媒体库…' : '正在载入媒体库内容…',
          ),
        ),
      );
      return slivers;
    }
    if (entries.isEmpty) {
      final filtering =
          settings.search.isNotEmpty ||
          settings.filter != LibraryWatchFilter.all ||
          settings.genre.isNotEmpty;
      if (source.lastScan == null && scan.busy && !filtering) {
        slivers.add(
          const SliverToBoxAdapter(child: IosLoadingState(label: '正在同步媒体库…')),
        );
      } else if (filtering) {
        slivers.add(
          SliverToBoxAdapter(
            child: IosEmptyState(
              icon: CupertinoIcons.search,
              title: '没有符合筛选条件的内容',
              message: '尝试清除搜索，或切换观看状态与题材。',
              actionLabel: '清除筛选',
              actionIcon: CupertinoIcons.xmark_circle,
              onAction: _clearFilters,
            ),
          ),
        );
      } else if (source.lastScan == null) {
        slivers.add(
          SliverToBoxAdapter(
            child: IosEmptyState(
              icon: CupertinoIcons.arrow_2_circlepath,
              title: scan.failed ? '媒体库同步失败' : '尚未同步媒体库',
              message: scan.failed ? '请检查服务器连接后重新同步。' : '从服务器同步后，电影与剧集可在此浏览。',
              actionLabel: scan.busy ? null : '立即同步',
              actionIcon: CupertinoIcons.arrow_2_circlepath,
              onAction: scan.busy
                  ? null
                  : () => unawaited(
                      ref.read(sourceScansProvider.notifier).scan(source.id),
                    ),
            ),
          ),
        );
      } else {
        slivers.add(
          const SliverToBoxAdapter(
            child: IosEmptyState(
              icon: CupertinoIcons.film,
              title: '这个媒体库还没有内容',
              message: '同步完成后，电影与剧集海报会显示在这里。',
            ),
          ),
        );
      }
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(height: iosBottomContentPadding(context)),
        ),
      );
      return slivers;
    }

    if (_selectionMode) {
      slivers.add(
        SliverToBoxAdapter(
          child: _IosBatchSelectionBar(
            selectedCount: _selected.length,
            totalCount: entries.length,
            busy: _batchBusy,
            processed: _batchProcessed,
            total: _batchTotal,
            onSelectAll: () => _selectAllEntries(entries),
            onClear: _clearSelection,
            onCancel: _cancelBatch,
            onActions: _selected.isEmpty || _batchBusy
                ? null
                : () => unawaited(_showBatchActions()),
          ),
        ),
      );
    }

    final videos = [
      for (final entry in entries)
        HomeVideo(
          source: source,
          entry: entry,
          favorite: entry.localFavorite,
          genres: entry.genres,
        ),
    ];
    if (_listView) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            2,
            20,
            iosBottomContentPadding(context) + 16,
          ),
          sliver: SliverList.separated(
            itemCount: videos.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final video = videos[index];
              final identity = video.item.identity;
              return _IosLibraryListItem(
                key: ValueKey(
                  'ios-library-item-${identity.sourceId}-${identity.localId}',
                ),
                video: video,
                selectionMode: _selectionMode,
                selected: _selected.contains(identity),
                onLongPress: _batchBusy
                    ? null
                    : () => _toggleSelected(identity),
                onTap: _selectionMode
                    ? () => _toggleSelected(identity)
                    : () => unawaited(
                        context.push(
                          iosWorkDetailLocation(video),
                          extra: video,
                        ),
                      ),
              );
            },
          ),
        ),
      );
    } else {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            2,
            20,
            iosBottomContentPadding(context) + 16,
          ),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              final columns = ((constraints.crossAxisExtent + gap) / 124)
                  .floor()
                  .clamp(2, 6);
              final width =
                  (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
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
                itemCount: videos.length,
                itemBuilder: (context, index) {
                  final video = videos[index];
                  final identity = video.item.identity;
                  return IosHomePosterCard(
                    key: ValueKey(
                      'ios-library-item-${identity.sourceId}-${identity.localId}',
                    ),
                    video: video,
                    width: width,
                    selectionMode: _selectionMode,
                    selected: _selected.contains(identity),
                    onLongPress: _batchBusy
                        ? null
                        : () => _toggleSelected(identity),
                    onTap: _selectionMode
                        ? () => _toggleSelected(identity)
                        : () => unawaited(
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
      );
    }
    return slivers;
  }

  void _toggleSelectionMode() {
    if (_batchBusy) return;
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selected.clear();
      _batchNotice = null;
    });
  }

  void _toggleSelected(MediaIdentity id) {
    if (_batchBusy) return;
    setState(() {
      _selectionMode = true;
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _selectAllEntries(List<VideoLibraryEntry> entries) {
    if (_batchBusy) return;
    setState(() {
      _selectionMode = true;
      _selected
        ..clear()
        ..addAll(entries.map((entry) => entry.item.identity));
    });
  }

  void _clearSelection() {
    if (_batchBusy) return;
    setState(() {
      _selected.clear();
      _batchNotice = null;
    });
  }

  Future<void> _showBatchActions() async {
    if (_batchBusy || _selected.isEmpty) return;
    final ids = _selected.toList(growable: false);
    final action = await showCupertinoModalPopup<_IosBatchAction>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: Text('已选 ${ids.length} 项'),
        message: const Text('批量操作只影响当前选中的媒体条目'),
        actions: [
          CupertinoActionSheetAction(
            key: const ValueKey('ios-batch-watched'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosBatchAction.watched),
            child: const Text('标记为已观看'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-batch-unwatched'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosBatchAction.unwatched),
            child: const Text('标记为未观看'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-batch-rate'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosBatchAction.rate),
            child: const Text('个人评级…'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-batch-clear-history'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosBatchAction.clearHistory),
            child: const Text('清除播放记录'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == _IosBatchAction.rate) {
      final choice = await showIosRatingPicker(
        context: context,
        title: '已选 ${ids.length} 项',
      );
      if (!mounted || choice == null) return;
      await _runBatch((_, _) async {
        await ref.read(iosSetRatingProvider)(
          ids,
          choice.clear ? null : choice.rating,
        );
        return (
          message: choice.clear
              ? '已清除 ${ids.length} 项的评级'
              : '已设为 ${choice.rating!.toStringAsFixed(0)} 星',
          error: false,
        );
      });
      return;
    }
    await _runBatch((cancellation, onProgress) async {
      switch (action) {
        case _IosBatchAction.watched:
        case _IosBatchAction.unwatched:
          final watched = action == _IosBatchAction.watched;
          final targets = await ref.read(iosExpandSeriesTargetsProvider)(ids);
          cancellation.check();
          final failed = await ref.read(iosMarkPlayedBatchProvider)(
            targets,
            watched,
            cancellation: cancellation,
            onProgress: onProgress,
          );
          return (
            message: failed == 0
                ? (watched
                      ? '已标记 ${targets.length} 项为已观看'
                      : '已标记 ${targets.length} 项为未观看')
                : '有 $failed 项未能写回远程服务器，本机状态已保存。',
            error: failed > 0,
          );
        case _IosBatchAction.clearHistory:
          final targets = await ref.read(iosExpandSeriesTargetsProvider)(ids);
          cancellation.check();
          final failed = await ref.read(iosClearHistoryBatchProvider)(
            targets,
            cancellation: cancellation,
            onProgress: onProgress,
          );
          return (
            message: failed == 0
                ? '已清除 ${targets.length} 项的播放记录'
                : '有 $failed 项未能清除远程播放记录，本机记录已清除。',
            error: failed > 0,
          );
        case _IosBatchAction.rate:
          throw StateError('Rating is handled before batch execution');
      }
    });
  }

  void _cancelBatch() {
    _batchCancel?.cancel();
  }

  Future<void> _runBatch(
    Future<({String message, bool error})> Function(
      ScanCancellation cancellation,
      void Function(int processed, int total) onProgress,
    )
    action,
  ) async {
    if (_batchBusy) return;
    final cancellation = ScanCancellation();
    setState(() {
      _batchBusy = true;
      _batchCancel = cancellation;
      _batchProcessed = 0;
      _batchTotal = 0;
      _batchNotice = null;
    });
    void updateProgress(int processed, int total) {
      if (!mounted || !identical(_batchCancel, cancellation)) return;
      if (processed == _batchProcessed && total == _batchTotal) return;
      setState(() {
        _batchProcessed = processed;
        _batchTotal = total;
      });
    }

    try {
      final result = await action(cancellation, updateProgress);
      if (!mounted) return;
      setState(() {
        _batchBusy = false;
        _batchCancel = null;
        _batchProcessed = 0;
        _batchTotal = 0;
        _batchNotice = result.message;
        _batchNoticeError = result.error;
        _selected.clear();
        _selectionMode = false;
      });
      ref.invalidate(embyVideoSnapshotProvider(widget.sourceId));
    } on ScanCancelled {
      if (!mounted) return;
      final processed = _batchProcessed;
      final total = _batchTotal;
      setState(() {
        _batchBusy = false;
        _batchCancel = null;
        _batchProcessed = 0;
        _batchTotal = 0;
        _batchNotice = total > 0
            ? '已取消批量操作，已写回 $processed / $total 项，本机状态已保存。'
            : '已取消批量操作。';
        _batchNoticeError = false;
        _selected.clear();
        _selectionMode = false;
      });
      ref.invalidate(embyVideoSnapshotProvider(widget.sourceId));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _batchBusy = false;
        _batchCancel = null;
        _batchProcessed = 0;
        _batchTotal = 0;
        _batchNotice = sourceErrorMessage(error);
        _batchNoticeError = true;
      });
    }
  }

  Future<void> _showFilterSheet(
    VideoLibrarySettings settings,
    List<String> genres,
  ) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) => IosBottomSheetPanel(
        title: '筛选',
        subtitle: '观看状态与题材',
        maxHeightFactor: .82,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _IosSheetSectionTitle(title: '观看状态'),
            for (final filter in LibraryWatchFilter.values)
              _IosSheetOptionRow(
                key: ValueKey('ios-library-filter-${filter.name}'),
                label: filter.label,
                selected: settings.filter == filter,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _changeSettings(
                    (current) => current.copyWith(filter: filter),
                  );
                },
              ),
            if (genres.isNotEmpty) ...[
              const SizedBox(height: 10),
              _IosSheetSectionTitle(title: '题材'),
              _IosSheetOptionRow(
                key: const ValueKey('ios-library-genre-all'),
                label: '全部题材',
                selected: settings.genre.isEmpty,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _changeSettings((current) => current.copyWith(genre: ''));
                },
              ),
              for (final genre in genres)
                _IosSheetOptionRow(
                  key: ValueKey('ios-library-genre-$genre'),
                  label: genre,
                  selected: settings.genre == genre,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _changeSettings(
                      (current) => current.copyWith(genre: genre),
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showGenreSheet(
    VideoLibrarySettings settings,
    List<String> genres,
  ) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) => IosBottomSheetPanel(
        title: '题材',
        subtitle: '只显示所选题材',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _IosSheetOptionRow(
              key: const ValueKey('ios-library-genre-all'),
              label: '全部题材',
              selected: settings.genre.isEmpty,
              onTap: () {
                Navigator.of(sheetContext).pop();
                _changeSettings((current) => current.copyWith(genre: ''));
              },
            ),
            for (final genre in genres)
              _IosSheetOptionRow(
                key: ValueKey('ios-library-genre-$genre'),
                label: genre,
                selected: settings.genre == genre,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _changeSettings((current) => current.copyWith(genre: genre));
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSortSheet(
    VideoLibrarySettings settings,
    List<VideoLibrarySort> sorts,
  ) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) {
        var current = settings;
        return StatefulBuilder(
          builder: (context, setSheetState) => IosBottomSheetPanel(
            title: '排序',
            subtitle: '排序方式与方向',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _IosSheetSwitchRow(
                  title: '倒序排列',
                  subtitle: '关闭时按正序排列',
                  value: current.reverse,
                  onChanged: (value) {
                    current = current.copyWith(reverse: value);
                    setSheetState(() {});
                    _changeSettings(
                      (latest) => latest.copyWith(reverse: value),
                    );
                  },
                ),
                const SizedBox(height: 6),
                for (final sort in sorts)
                  _IosSheetOptionRow(
                    key: ValueKey('ios-library-sort-${sort.name}'),
                    label: sort.label,
                    selected: current.sort == sort,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _changeSettings((latest) => latest.copyWith(sort: sort));
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _IosScopeChip extends StatelessWidget {
  const _IosScopeChip({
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
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: selected ? p.accent : p.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? p.accent : p.separator.withValues(alpha: .65),
              width: .7,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosText.footnote(
              p,
              color: selected ? p.onAccent : p.label,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _IosLibraryToolbar extends StatelessWidget {
  const _IosLibraryToolbar({
    required this.settings,
    required this.genres,
    required this.listView,
    required this.selectionMode,
    required this.onFilter,
    required this.onSort,
    required this.onGenre,
    required this.onToggleLayout,
    required this.onToggleSelection,
  });

  final VideoLibrarySettings settings;
  final List<String> genres;
  final bool listView;
  final bool selectionMode;
  final VoidCallback onFilter, onSort;
  final VoidCallback? onGenre;
  final VoidCallback onToggleLayout;
  final VoidCallback onToggleSelection;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _IosToolbarChip(
                    key: const ValueKey('ios-library-filter-button'),
                    icon: CupertinoIcons.line_horizontal_3_decrease,
                    label: settings.filter == LibraryWatchFilter.all
                        ? '全部'
                        : settings.filter.label,
                    onTap: onFilter,
                  ),
                  const SizedBox(width: 8),
                  _IosToolbarChip(
                    key: const ValueKey('ios-library-sort-button'),
                    icon: CupertinoIcons.arrow_up_arrow_down,
                    label:
                        '${settings.sort.label}${settings.reverse ? ' ↓' : ' ↑'}',
                    onTap: onSort,
                  ),
                  if (genres.isNotEmpty || settings.genre.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _IosToolbarChip(
                      key: const ValueKey('ios-library-genre-button'),
                      icon: CupertinoIcons.tag,
                      label: settings.genre.isEmpty ? '题材' : settings.genre,
                      selected: settings.genre.isNotEmpty,
                      onTap: onGenre,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          Semantics(
            button: true,
            selected: selectionMode,
            label: selectionMode ? '完成选择' : '选择媒体',
            child: CupertinoButton(
              key: const ValueKey('ios-library-select-button'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: onToggleSelection,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selectionMode ? p.accent : p.card,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selectionMode
                        ? p.accent
                        : p.separator.withValues(alpha: .65),
                    width: .7,
                  ),
                ),
                child: Icon(
                  selectionMode
                      ? CupertinoIcons.checkmark
                      : CupertinoIcons.checkmark_circle,
                  size: 18,
                  color: selectionMode ? p.onAccent : p.label,
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          Semantics(
            button: true,
            label: listView ? '切换为海报网格' : '切换为列表',
            child: CupertinoButton(
              key: const ValueKey('ios-library-layout-button'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: onToggleLayout,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: p.card,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: p.separator.withValues(alpha: .65),
                    width: .7,
                  ),
                ),
                child: Icon(
                  listView
                      ? CupertinoIcons.square_grid_2x2
                      : CupertinoIcons.list_bullet,
                  size: 18,
                  color: p.label,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IosBatchSelectionBar extends StatelessWidget {
  const _IosBatchSelectionBar({
    required this.selectedCount,
    required this.totalCount,
    required this.busy,
    required this.processed,
    required this.total,
    required this.onSelectAll,
    required this.onClear,
    required this.onCancel,
    required this.onActions,
  });

  final int selectedCount, totalCount, processed, total;
  final bool busy;
  final VoidCallback onSelectAll, onClear, onCancel;
  final VoidCallback? onActions;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final allSelected = totalCount > 0 && selectedCount == totalCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Container(
        key: const ValueKey('ios-library-selection-bar'),
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: p.separator.withValues(alpha: .65),
            width: .6,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '已选 $selectedCount 项',
                key: const ValueKey('ios-library-selected-count'),
                style: IosText.footnote(
                  p,
                  color: selectedCount > 0 ? p.accent : p.secondaryLabel,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (busy) ...[
              Text(
                total > 0 ? '处理中 $processed/$total' : '处理中…',
                key: const ValueKey('ios-library-batch-progress'),
                style: IosText.caption(p, color: p.secondaryLabel),
              ),
              const SizedBox(width: 4),
              CupertinoButton(
                key: const ValueKey('ios-library-batch-cancel'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                minimumSize: const Size(44, 34),
                color: p.fill,
                borderRadius: BorderRadius.circular(10),
                onPressed: onCancel,
                child: Text(
                  '取消',
                  style: IosText.footnote(
                    p,
                    color: p.accent,
                  ).copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ] else ...[
              IosInlineAction(
                key: const ValueKey('ios-library-select-all'),
                label: allSelected ? '清除' : '全选',
                onPressed: allSelected ? onClear : onSelectAll,
              ),
              const SizedBox(width: 4),
              CupertinoButton(
                key: const ValueKey('ios-library-batch-actions'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                minimumSize: const Size(44, 34),
                color: p.accent,
                disabledColor: p.accent.withValues(alpha: .35),
                borderRadius: BorderRadius.circular(10),
                onPressed: onActions,
                child: Text(
                  '批量操作',
                  style: IosText.footnote(
                    p,
                    color: p.onAccent,
                  ).copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IosToolbarChip extends StatelessWidget {
  const _IosToolbarChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : p.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: .42)
                  : p.separator.withValues(alpha: .65),
              width: .7,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? p.accent : p.secondaryLabel,
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.footnote(
                    p,
                    color: selected ? p.accent : p.label,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                CupertinoIcons.chevron_down,
                size: 10,
                color: selected ? p.accent : p.tertiaryLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosLibraryListItem extends StatelessWidget {
  const _IosLibraryListItem({
    required this.video,
    required this.onTap,
    this.selectionMode = false,
    this.selected = false,
    this.onLongPress,
    super.key,
  });

  final HomeVideo video;
  final VoidCallback onTap;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final item = video.item;
    final progress = video.entry.progress;
    final watched = video.entry.record.watched;
    final rating = item.remote?.rating ?? video.metadataRating;
    final kind = mediaTypes[item.displayType] ?? '媒体';
    final meta = [
      if (item.year != null) '${item.year}',
      kind,
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
      if (watched)
        '已看'
      else if (progress > .02 && progress < .98)
        '已看 ${(progress * 100).round()}%',
    ].join(' · ');
    final genres = video.genres.take(3).join(' · ');
    final semantic = [
      item.title,
      meta,
      if (genres.isNotEmpty) genres,
    ].join('，');
    return GestureDetector(
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: IosCard(
        onTap: onTap,
        semanticLabel: semantic,
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selectionMode) ...[
              Padding(
                padding: const EdgeInsets.only(top: 33, right: 8),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: selected ? p.accent : p.fill,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? p.accent
                          : p.separator.withValues(alpha: .9),
                      width: 1.2,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          CupertinoIcons.checkmark,
                          size: 13,
                          color: p.onAccent,
                        )
                      : null,
                ),
              ),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 60,
                height: 90,
                child: LocalMediaArtwork(
                  source: video.source,
                  item: item,
                  minimumDecodeWidth: homePosterDecodeWidth,
                  placeholder: IosHomeArtworkPlaceholder(
                    video: video,
                    landscape: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: IosText.headline(p),
                        ),
                      ),
                      if (watched) ...[
                        const SizedBox(width: 6),
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            CupertinoIcons.checkmark_circle_fill,
                            size: 17,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.footnote(p),
                    ),
                  if (genres.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      genres,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.caption(p, color: p.tertiaryLabel),
                    ),
                  ],
                  if (!watched && progress > .02 && progress < .98) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        height: 3,
                        color: p.fill,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress,
                          child: Container(color: p.accent),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 28),
              child: Icon(
                CupertinoIcons.chevron_right,
                size: 15,
                color: p.tertiaryLabel,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IosSheetSectionTitle extends StatelessWidget {
  const _IosSheetSectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
      child: Text(
        title,
        style: IosText.caption(p).copyWith(fontSize: 11, letterSpacing: .2),
      ),
    );
  }
}

class _IosSheetOptionRow extends StatelessWidget {
  const _IosSheetOptionRow({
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
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: p.separator.withValues(alpha: .5),
                width: .5,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style:
                      IosText.callout(
                        p,
                        color: selected ? p.accent : p.label,
                      ).copyWith(
                        fontSize: 14.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                ),
              ),
              if (selected)
                Icon(CupertinoIcons.checkmark_alt, size: 16, color: p.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSheetSwitchRow extends StatelessWidget {
  const _IosSheetSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title, subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 0, 4),
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: IosText.callout(p)
                        .copyWith(fontSize: 14.5, height: 1.2),
                  ),
                  Text(
                    subtitle,
                    style: IosText.caption(p)
                        .copyWith(fontSize: 11.5, height: 1.2),
                  ),
                ],
              ),
            ),
            Transform.scale(
              scale: .86,
              child: CupertinoSwitch(
                key: const ValueKey('ios-library-sort-reverse'),
                value: value,
                activeTrackColor: p.accent,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
