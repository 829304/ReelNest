import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/library_controls.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/widgets/scroll_hover_scope.dart';
import '../../../ui/widgets/video_library_page_header.dart';
import '../../home/application/home_providers.dart';
import '../../home/domain/home_snapshot.dart';
import '../../collections/application/manual_video_collection_providers.dart';
import '../../collections/application/manual_video_collection_ui_providers.dart';
import '../../collections/presentation/manual_video_collection_cover.dart';
import '../../collections/presentation/manual_video_collection_menu.dart';
import '../../collections/application/smart_video_collection_providers.dart';
import '../../collections/application/smart_video_collection_ui_providers.dart';
import '../../collections/presentation/video_collection_actions.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../music/application/music_providers.dart';
import '../../music/domain/music_library.dart';
import '../../music/presentation/music_library_page.dart';
import '../../playback/application/playback_providers.dart';
import '../application/emby_library_providers.dart';
import '../application/emby_providers.dart';
import '../application/local_library_providers.dart';
import '../application/public_video_library_providers.dart';
import '../application/source_providers.dart';
import '../../vault/presentation/vault_page.dart';
import '../application/url_video_providers.dart';
import '../domain/emby_library.dart';
import 'emby_detail_extras.dart';
import 'emby_library_selection_bar.dart';
import 'emby_video_library_page.dart';
import 'external_playback_actions.dart';
import 'emby_video_context_menu.dart';
import 'local_media_artwork.dart';
import 'video_library_page_state.dart';

typedef _ManualLibrarySort = ({VideoLibrarySort? sort});

/// Desktop translation of MediaLib's LibraryView for file and URL sources.
class SourceLibraryPage extends ConsumerStatefulWidget {
  const SourceLibraryPage({
    required this.sourceId,
    this.libraryId,
    this.section = EmbyVideoSection.videos,
    this.musicSection = MusicLibrarySection.songs,
    this.publicCategory,
    this.manualCollectionId,
    this.smartCollectionId,
    super.key,
  });

  const SourceLibraryPage.public({
    required PublicVideoCategory category,
    super.key,
  }) : sourceId = 'public-video',
       libraryId = null,
       section = EmbyVideoSection.videos,
       musicSection = MusicLibrarySection.songs,
       publicCategory = category,
       manualCollectionId = null,
       smartCollectionId = null;

  const SourceLibraryPage.manual({required String collectionId, super.key})
    : sourceId = 'manual-video',
      libraryId = collectionId,
      section = EmbyVideoSection.videos,
      musicSection = MusicLibrarySection.songs,
      publicCategory = null,
      manualCollectionId = collectionId,
      smartCollectionId = null;

  const SourceLibraryPage.smart({required String collectionId, super.key})
    : sourceId = 'smart-video',
      libraryId = collectionId,
      section = EmbyVideoSection.videos,
      musicSection = MusicLibrarySection.songs,
      publicCategory = null,
      manualCollectionId = null,
      smartCollectionId = collectionId;

  final String sourceId;
  final String? libraryId;
  final EmbyVideoSection section;
  final MusicLibrarySection musicSection;
  final PublicVideoCategory? publicCategory;
  final String? manualCollectionId;
  final String? smartCollectionId;
  @override
  ConsumerState<SourceLibraryPage> createState() => _SourceLibraryPageState();
}

class _SourceLibraryPageState extends ConsumerState<SourceLibraryPage>
    with VideoLibraryPageState<SourceLibraryPage> {
  String? _settingsError;
  bool _collectionOrder = true;
  String? _musicSourceId;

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
    pageGeneration++;
    loadSettings(
      () => _destination,
      onLoaded: (settings) {
        if (widget.manualCollectionId != null) {
          _collectionOrder = settings.collectionOrder ?? true;
        }
        _settingsError = null;
        searchController.text = settings.search;
      },
      onError: (error) => _settingsError = error,
    );
  }

  @override
  void didUpdateWidget(SourceLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId ||
        oldWidget.libraryId != widget.libraryId ||
        oldWidget.section != widget.section ||
        oldWidget.publicCategory != widget.publicCategory ||
        oldWidget.manualCollectionId != widget.manualCollectionId ||
        oldWidget.smartCollectionId != widget.smartCollectionId) {
      resetSearch();
      librarySettings = null;
      _settingsError = null;
      clearSelection();
      _collectionOrder = true;
      _musicSourceId = null;
      resetScroll();
      _loadSettings();
    }
  }

  @override
  void changeSettings(VideoLibrarySettings value, {bool persist = true}) {
    setState(() => librarySettings = value);
    resetScroll();
    if (persist) saveSettings(_destination, value);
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

  Future<void> _markLocal(
    List<MediaIdentity> ids,
    bool watched, {
    required bool clear,
  }) async {
    final playback = ref.read(playbackRepositoryProvider);
    final sources = ref.read(sourceRepositoryProvider);
    final home = ref.read(homePlaybackRevisionsProvider.notifier);
    final targets = await _descendants(ids);
    if (clear) {
      await playback.clearHistory(targets);
    } else {
      await playback.markWatched(targets, watched);
    }
    final sourceIds = targets.map((id) => id.sourceId).toSet();
    sources.traceChanged(sourceIds: sourceIds);
    home.refresh(sourceIds);
  }

  String _markMessage(bool watched, bool clear) => clear
      ? '播放记录已清除'
      : watched
      ? '已标记为已观看'
      : '已标记为未观看';

  Future<void> _mark(bool watched, {bool clear = false}) => batch((ids) async {
    await _markLocal(ids, watched, clear: clear);
    return _markMessage(watched, clear);
  });

  Future<void> _batchSmart(
    Map<String, MediaSource> sources,
    String successMessage,
    Future<int> Function(List<MediaIdentity> ids, bool remote) work,
  ) => runBatch((ids) async {
    final groups = <String, List<MediaIdentity>>{};
    for (final id in ids) {
      groups.putIfAbsent(id.sourceId, () => []).add(id);
    }

    Future<({Object? error, int failedUploads})> runGroup(
      MapEntry<String, List<MediaIdentity>> group,
    ) async {
      try {
        final source = sources[group.key];
        if (source == null) throw const SourceFailure('媒体源已移除，请刷新媒体库。');
        final failedUploads = await work(
          group.value,
          source.kind.isRemoteVideoSource,
        );
        return (error: null, failedUploads: failedUploads);
      } catch (error) {
        return (error: error, failedUploads: 0);
      }
    }

    final results = await Future.wait(groups.entries.map(runGroup));
    final errors = results.map((result) => result.error).nonNulls.toList();
    final failedUploads = results.fold(0, (sum, r) => sum + r.failedUploads);
    if (errors.length == results.length) {
      if (errors.length == 1) throw errors.single;
      return (
        message: '${errors.length} 个来源操作失败。${sourceErrorMessage(errors.first)}',
        kind: AppFeedbackKind.error,
      );
    }
    if (errors.isEmpty && failedUploads == 0) {
      return (message: successMessage, kind: AppFeedbackKind.success);
    }
    return (
      message: [
        if (errors.isNotEmpty)
          '${results.length - errors.length} 个来源已处理，${errors.length} 个来源操作失败。',
        if (failedUploads > 0) '已处理条目的本机状态已保存，$failedUploads 个条目未能写回远程服务器。',
      ].join('\n'),
      kind: AppFeedbackKind.warning,
    );
  });

  Future<void> _markSmart(
    bool watched,
    Map<String, MediaSource> sources, {
    bool clear = false,
  }) => _batchSmart(sources, _markMessage(watched, clear), (ids, remote) async {
    if (!remote) {
      await _markLocal(ids, watched, clear: clear);
      return 0;
    }
    final library = ref.read(embyLibraryRepositoryProvider);
    final connection = ref.read(embyConnectionProvider);
    await prepareEmbySeries(ref, ids);
    final targets = await library.targets(ids, descendants: true);
    return connection.markPlayed(
      targets.map((item) => item.identity),
      watched,
      clearHistory: clear,
    );
  });

  Future<void> _watchlistSmart(Map<String, MediaSource> sources) =>
      _batchSmart(sources, '已加入想看', (ids, remote) async {
        if (remote) {
          await ref
              .read(embyLibraryRepositoryProvider)
              .setWatchlistMany(ids, true);
        } else {
          await ref
              .read(videoPreferencesRepositoryProvider)
              .setWatchlistMany(ids, true);
        }
        return 0;
      });

  Future<void> _ratingSmart(Map<String, MediaSource> sources, double? rating) =>
      _batchSmart(sources, rating == null ? '已清除评级' : '评级已更新', (
        ids,
        remote,
      ) async {
        if (remote) {
          await ref.read(embyLibraryRepositoryProvider).setRating(ids, rating);
        } else {
          await ref
              .read(videoPreferencesRepositoryProvider)
              .setRatingMany(ids, rating);
        }
        return 0;
      });

  Future<void> _remove(Map<String, MediaSource> sources) async {
    final selectedSources = {
      for (final id in selected) id.sourceId: ?sources[id.sourceId],
    };
    final containsUrl = selectedSources.values.any(
      (source) => source.kind == MediaSourceKind.url,
    );
    final containsFile = selectedSources.values.any(
      (source) => source.kind.isDirectorySource,
    );
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmationDialog(
        title: '移出所选 ${selected.length} 个条目？',
        message:
            widget.publicCategory != null || widget.smartCollectionId != null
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
    await batch((ids) async {
      if (widget.publicCategory != null || widget.smartCollectionId != null) {
        await ref
            .read(sourceRepositoryProvider)
            .removeIndexedItems(ids.toSet());
        if (mounted) {
          setState(() {
            clearSelection();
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
          clearSelection();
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

  Future<void> _editCollection(ManualVideoCollection collection) =>
      withCollectionFeedback(context, () async {
        final saved = await editManualCollection(context, ref, collection);
        if (mounted && saved) {
          showAppToast(context, '集合已保存', kind: AppFeedbackKind.success);
        }
      });

  Future<void> _toggleCollectionHome(ManualVideoCollection collection) =>
      withCollectionFeedback(
        context,
        () => toggleManualCollectionHome(ref, collection),
        success: collection.showOnHome ? '已取消首页展示' : '已在首页展示',
      );

  Future<void> _editSmartCollection(SmartVideoCollection collection) =>
      withCollectionFeedback(context, () async {
        final saved = await editSmartCollection(context, ref, collection);
        if (mounted && saved) {
          showAppToast(context, '智能集合已保存', kind: AppFeedbackKind.success);
        }
      });

  Future<void> _toggleSmartCollectionHome(SmartVideoCollection collection) =>
      withCollectionFeedback(
        context,
        () => toggleSmartCollectionHome(ref, collection),
        success: collection.showOnHome ? '已从首页移除' : '已发布到首页',
      );

  Future<void> _removeFromCollection() => batch((ids) async {
    final collectionId = widget.manualCollectionId!;
    await ref
        .read(manualVideoCollectionRepositoryProvider)
        .remove(collectionId, ids);
    if (mounted) {
      setState(() {
        clearSelection();
      });
    }
    return '已从集合移除';
  });

  void _scanManual(Iterable<MediaSource> sources) {
    final matching = sources.where((source) {
      if (!source.kind.isDirectorySource) return false;
      return !const {
        SourceMediaType.music,
        SourceMediaType.photo,
        SourceMediaType.privateCollection,
      }.contains(source.mediaType);
    }).toList();
    if (matching.isEmpty) {
      showAppToast(context, '当前没有可扫描的公开视频来源。', kind: AppFeedbackKind.warning);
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
    final collectionId = widget.manualCollectionId;
    final smartCollectionId = widget.smartCollectionId;
    final source =
        category == null && collectionId == null && smartCollectionId == null
        ? sourceById[widget.sourceId]
        : null;
    if (source?.mediaType == SourceMediaType.privateCollection &&
        !vaultRouteVisible(context, ref)) {
      return const VaultReturnPanel();
    }
    final ftpAuto =
        source?.kind == MediaSourceKind.ftp &&
        source?.mediaType == SourceMediaType.auto;
    final showFtpMusic = ftpAuto && _musicSourceId == widget.sourceId;
    if (source?.mediaType == SourceMediaType.music || showFtpMusic) {
      return MusicLibraryPage(
        sourceId: widget.sourceId,
        section: showFtpMusic ? MusicLibrarySection.songs : widget.musicSection,
        onBackToVideo: showFtpMusic
            ? () => setState(() => _musicSourceId = null)
            : null,
      );
    }
    final hasFtpMusic =
        ftpAuto &&
        ref.watch(
          musicLibraryProvider.select(
            (snapshot) =>
                snapshot.value?.tracks.any(
                  (track) => track.identity.sourceId == widget.sourceId,
                ) ??
                false,
          ),
        );
    if (category == null &&
        collectionId == null &&
        smartCollectionId == null &&
        source?.kind.isRemoteVideoSource == true) {
      return EmbyVideoLibraryPage(destination: _destination);
    }
    final collections = collectionId == null
        ? null
        : ref.watch(manualVideoCollectionsProvider);
    final collection = collections?.value
        ?.where((value) => value.id == collectionId)
        .firstOrNull;
    final collectionPreviews = collectionId == null
        ? null
        : ref.watch(manualVideoCollectionEntriesProvider(collectionId));
    final smartCollections = smartCollectionId == null
        ? null
        : ref.watch(smartVideoCollectionsProvider);
    final smartCollection = smartCollections?.value
        ?.where((value) => value.id == smartCollectionId)
        .firstOrNull;
    final smartCollectionEntries = smartCollectionId == null
        ? null
        : ref.watch(smartVideoCollectionEntriesProvider(smartCollectionId));
    final palette = SourceSheetPalette.of(context);
    final settings = librarySettings;
    final readyForResults = smartCollectionId != null
        ? smartCollections?.hasValue == true && smartCollection != null
        : collectionId != null
        ? collections?.hasValue == true && collection != null
        : category != null
        ? sources.hasValue
        : source != null;
    final results = settings == null || !readyForResults
        ? null
        : smartCollectionId != null
        ? ref.watch(
            smartVideoCollectionLibraryProvider((
              collectionId: smartCollectionId,
              settings: settings,
            )),
          )
        : collectionId != null
        ? ref.watch(
            manualVideoCollectionLibraryProvider((
              collectionId: collectionId,
              settings: settings,
              collectionOrder: _collectionOrder,
            )),
          )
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
    final collectionEligibleSelected =
        entries
            ?.where(
              (entry) =>
                  selected.contains(entry.item.identity) &&
                  sourceById[entry.item.identity.sourceId] != null &&
                  canAddToManualVideoCollection(
                    sourceById[entry.item.identity.sourceId]!,
                    entry.item,
                  ),
            )
            .map((entry) => entry.item.identity)
            .toList() ??
        const <MediaIdentity>[];
    final publicCategoryEntries = category == null
        ? null
        : ref.watch(publicVideoCategoryEntriesProvider(category));
    final optionEntries =
        smartCollectionEntries?.value?.map((video) => video.entry).toList() ??
        collectionPreviews?.value?.map((video) => video.entry).toList() ??
        publicCategoryEntries?.value ??
        entries;
    final cachedIds = (ref.watch(embyCachedVideosProvider).value ?? const [])
        .where(
          (entry) =>
              category != null ||
              collectionId != null ||
              smartCollectionId != null ||
              entry.identity.sourceId == widget.sourceId,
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
              .expand((entry) => entry.genres)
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
    final scanSources = collectionId != null || smartCollectionId != null
        ? sourceById.values
              .where(
                (source) =>
                    source.kind.isDirectorySource &&
                    !const {
                      SourceMediaType.music,
                      SourceMediaType.photo,
                      SourceMediaType.privateCollection,
                    }.contains(source.mediaType),
              )
              .toList()
        : category == null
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
    final title =
        smartCollection?.name ??
        collection?.name ??
        category?.label ??
        source?.name ??
        '媒体库';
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
                  'source-library-${smartCollectionId ?? collectionId ?? widget.sourceId}',
                ),
                controller: scrollController,
                slivers: [
                  inset(
                    _header(
                      title,
                      settings != null,
                      entries?.length ?? 0,
                      scanning,
                      smartCollectionId != null ||
                          collectionId != null ||
                          category != null ||
                          source?.kind.isDirectorySource == true,
                      smartCollectionId != null || collectionId != null
                          ? () => _scanManual(sourceById.values)
                          : category == null
                          ? () => ref
                                .read(sourceScansProvider.notifier)
                                .scan(widget.sourceId)
                          : () => _scanPublic(sourceById.values, category),
                      palette,
                      collection: collection,
                      collectionItems: collectionPreviews?.value ?? const [],
                      smartCollection: smartCollection,
                      showMusic: hasFtpMusic,
                    ),
                  ),
                  if (settings != null && readyForResults)
                    inset(
                      LibraryControlBar(
                        remote: false,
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
                              onPressed: () => changeSettings(
                                settings.copyWith(filter: filter),
                              ),
                            ),
                        ],
                        trailing: [
                          if (((category != null && categoryHasCached) ||
                                  (smartCollectionId != null &&
                                      categoryHasCached) ||
                                  source?.kind == MediaSourceKind.url) &&
                              (cachedIds.isNotEmpty || settings.cachedOnly))
                            _LibraryFilterChip(
                              key: const ValueKey(
                                'local-library-filter-cached',
                              ),
                              title: '已缓存',
                              selected: settings.cachedOnly,
                              palette: palette,
                              onPressed: () => changeSettings(
                                settings.copyWith(
                                  cachedOnly: !settings.cachedOnly,
                                ),
                                persist: false,
                              ),
                            ),
                          if (genres.isNotEmpty || settings.genre.isNotEmpty)
                            AppMenuControl<String>(
                              key: const ValueKey('local-library-genre-menu'),
                              value: settings.genre,
                              label: settings.genre.isEmpty
                                  ? '全部类型'
                                  : settings.genre,
                              values: [
                                '',
                                ...genres,
                                if (settings.genre.isNotEmpty &&
                                    !genres.contains(settings.genre))
                                  settings.genre,
                              ],
                              itemLabel: (value) =>
                                  value.isEmpty ? '全部类型' : value,
                              onSelected: (genre) => changeSettings(
                                settings.copyWith(genre: genre),
                              ),
                            ),
                          if (collectionId != null)
                            AppMenuControl<_ManualLibrarySort>(
                              key: const ValueKey('local-library-sort-menu'),
                              value: (
                                sort: _collectionOrder ? null : settings.sort,
                              ),
                              label: _collectionOrder
                                  ? '集合顺序 · ${settings.reverse ? '倒序' : '正序'}'
                                  : '${settings.sort.label} · ${settings.reverse ? '倒序' : '正序'}',
                              values: [
                                const (sort: null),
                                for (final sort in sorts) (sort: sort),
                              ],
                              itemLabel: (value) => value.sort?.label ?? '集合顺序',
                              onSelected: (value) {
                                final collectionOrder = value.sort == null;
                                final reverse = collectionOrder
                                    ? _collectionOrder
                                          ? !settings.reverse
                                          : false
                                    : !_collectionOrder &&
                                          value.sort == settings.sort
                                    ? !settings.reverse
                                    : false;
                                setState(
                                  () => _collectionOrder = collectionOrder,
                                );
                                changeSettings(
                                  settings.copyWith(
                                    sort: value.sort ?? settings.sort,
                                    reverse: reverse,
                                    collectionOrder: collectionOrder,
                                  ),
                                );
                              },
                            )
                          else
                            AppMenuControl<VideoLibrarySort>(
                              key: const ValueKey('local-library-sort-menu'),
                              value: sorts.contains(settings.sort)
                                  ? settings.sort
                                  : VideoLibrarySort.title,
                              label:
                                  '${settings.sort.label} · ${settings.reverse ? '倒序' : '正序'}',
                              values: sorts,
                              itemLabel: (value) => value.label,
                              onSelected: (sort) => changeSettings(
                                settings.copyWith(
                                  sort: sort,
                                  reverse: sort == settings.sort
                                      ? !settings.reverse
                                      : false,
                                ),
                              ),
                            ),
                          libraryRefinements(
                            settings,
                            optionEntries ?? const [],
                            sources: sourceById,
                          ),
                          libraryViewControls(),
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
                    collectionId,
                    collections,
                    smartCollectionId,
                    smartCollections,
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
            bottom: selectionMode ? 94 : 18,
            child: libraryScrollToTop(
              context,
              palette,
              scrollController,
              remote: false,
            ),
          ),
          if (selectionMode && readyForResults)
            Positioned(
              left: 32,
              right: 32,
              bottom: 16,
              child: EmbyLibrarySelectionBar(
                count: selected.length,
                allSelected: allSelected(entries),
                busy: batchBusy,
                onSelectAll: () => toggleVisibleSelection(entries),
                onWatched: smartCollectionId == null
                    ? _mark
                    : (watched) => _markSmart(watched, sourceById),
                onWatchlist: smartCollectionId == null
                    ? () => batch((ids) async {
                        await ref
                            .read(videoPreferencesRepositoryProvider)
                            .setWatchlistMany(ids, true);
                        return '已加入想看';
                      })
                    : () => _watchlistSmart(sourceById),
                onRating: smartCollectionId == null
                    ? (rating) => batch((ids) async {
                        await ref
                            .read(videoPreferencesRepositoryProvider)
                            .setRatingMany(ids, rating);
                        return rating == null ? '已清除评级' : '评级已更新';
                      })
                    : (rating) => _ratingSmart(sourceById, rating),
                onClearHistory: smartCollectionId == null
                    ? () => _mark(false, clear: true)
                    : () => _markSmart(false, sourceById, clear: true),
                collectionActions: collectionEligibleSelected.isEmpty
                    ? null
                    : ManualVideoCollectionBatchMenu(
                        items: collectionEligibleSelected,
                        currentCollectionId: collectionId,
                      ),
                removeLabel: collectionId == null ? '移出库' : '移出集合',
                onRemove: collectionId == null
                    ? () => _remove(sourceById)
                    : _removeFromCollection,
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
    SourceSheetPalette palette, {
    ManualVideoCollection? collection,
    List<HomeVideo> collectionItems = const [],
    SmartVideoCollection? smartCollection,
    bool showMusic = false,
  }) {
    final search = librarySearchField(title, ready, palette, remote: false);
    return VideoLibraryPageHeader(
      browse: true,
      title: title,
      subtitle: collection == null
          ? '浏览、筛选和管理当前内容 · $count 项'
          : '按集合顺序整理专题片单 · $count 项',
      leading: collection == null
          ? null
          : ManualVideoCollectionCover(
              items: collectionItems,
              size: 76,
              radius: 16,
              maxTiles: 4,
            ),
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 226, child: search),
          if (showMusic) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('source-library-music'),
              onPressed: () => setState(() => _musicSourceId = widget.sourceId),
              icon: const Icon(Icons.music_note_outlined, size: 17),
              label: const Text('音乐'),
            ),
          ],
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
          if (smartCollection != null) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('smart-collection-edit-rules'),
              onPressed: batchBusy
                  ? null
                  : () => _editSmartCollection(smartCollection),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('编辑规则'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('smart-collection-home-toggle'),
              onPressed: batchBusy
                  ? null
                  : () =>
                        unawaited(_toggleSmartCollectionHome(smartCollection)),
              icon: Icon(
                smartCollection.showOnHome
                    ? Icons.visibility_off_outlined
                    : Icons.home_outlined,
                size: 16,
              ),
              label: Text(smartCollection.showOnHome ? '从首页移除' : '发布到首页'),
            ),
          ],
          if (collection != null) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('manual-collection-edit'),
              onPressed: batchBusy ? null : () => _editCollection(collection),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('编辑'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('manual-collection-home-toggle'),
              onPressed: batchBusy
                  ? null
                  : () => unawaited(_toggleCollectionHome(collection)),
              icon: Icon(
                collection.showOnHome
                    ? Icons.home_rounded
                    : Icons.home_outlined,
                size: 16,
              ),
              label: Text(collection.showOnHome ? '取消首页展示' : '首页展示'),
            ),
          ],
          const SizedBox(width: 10),
          OutlinedButton.icon(
            key: const ValueKey('local-library-select'),
            onPressed: batchBusy ? null : toggleSelectionMode,
            icon: Icon(
              selectionMode
                  ? Icons.check_circle_rounded
                  : Icons.check_circle_outline_rounded,
              size: 17,
            ),
            label: Text(selectionMode ? '完成' : '选择'),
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
    String? collectionId,
    AsyncValue<List<ManualVideoCollection>>? collections,
    String? smartCollectionId,
    AsyncValue<List<SmartVideoCollection>>? smartCollections,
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
          kind: retry == null
              ? AppFeedbackKind.information
              : AppFeedbackKind.error,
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
    if (smartCollectionId != null && smartCollections?.hasError == true) {
      return [
        status(
          key: const ValueKey('smart-collection-load-error'),
          icon: Icons.error_outline_rounded,
          title: '无法读取智能集合',
          message: sourceErrorMessage(smartCollections!.error!),
          action: '重试',
          retry: () => ref.invalidate(smartVideoCollectionsProvider),
        ),
      ];
    }
    if (smartCollectionId != null &&
        smartCollections?.hasValue == true &&
        !smartCollections!.value!.any(
          (value) => value.id == smartCollectionId,
        )) {
      return [
        status(
          key: const ValueKey('smart-collection-removed'),
          icon: Icons.auto_awesome_outlined,
          title: '此智能集合已删除。',
          message: '媒体文件和播放记录仍然保留，可以从侧边栏打开其他集合。',
        ),
      ];
    }
    if (collectionId != null && collections?.hasError == true) {
      return [
        status(
          key: const ValueKey('manual-collection-load-error'),
          icon: Icons.error_outline_rounded,
          title: '无法读取集合',
          message: sourceErrorMessage(collections!.error!),
          action: '重试',
          retry: () => ref.invalidate(manualVideoCollectionsProvider),
        ),
      ];
    }
    if (collectionId != null &&
        collections?.hasValue == true &&
        !collections!.value!.any((value) => value.id == collectionId)) {
      return [
        status(
          key: const ValueKey('manual-collection-removed'),
          icon: Icons.inventory_2_outlined,
          title: '此集合已删除。',
          message: '媒体文件和播放记录仍然保留，可以从侧边栏打开其他集合。',
        ),
      ];
    }
    if (sources.hasError &&
        (source == null || publicCategory != null || collectionId != null)) {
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
    if (smartCollectionId == null &&
        collectionId == null &&
        publicCategory == null &&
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
    if ((smartCollectionId == null &&
            collectionId == null &&
            publicCategory == null &&
            source == null) ||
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
            if (smartCollectionId != null) {
              ref.invalidate(
                smartVideoCollectionEntriesProvider(smartCollectionId),
              );
              ref.invalidate(smartVideoCollectionLibraryProvider);
            } else if (collectionId != null) {
              ref.invalidate(
                manualVideoCollectionEntriesProvider(collectionId),
              );
              ref.invalidate(manualVideoCollectionLibraryProvider);
            } else if (publicCategory == null) {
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
                  : smartCollectionId != null
                  ? '当前没有符合规则的内容。可以编辑规则，或等待媒体库更新。'
                  : collectionId != null
                  ? '集合中还没有内容。可以在任意公开视频的菜单中选择“加入集合”。'
                  : publicCategory == null
                  ? '没有可显示的媒体。请检查来源或重新扫描。'
                  : '接入媒体源并完成扫描后，内容会自动归入此页。',
            ),
          ];
        }
        return [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(32, 8, 32, selectionMode ? 130 : 28),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                return SliverGrid.builder(
                  gridDelegate: libraryGrid(
                    context,
                    constraints.crossAxisExtent,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (itemContext, index) {
                    final entry = entries[index];
                    final itemSource =
                        sourceById[entry.item.identity.sourceId] ?? source;
                    if (itemSource == null) return const SizedBox.shrink();
                    final card = LocalMediaCard(
                      libraryEntry: entry,
                      listView: listView,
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
                      selectionMode: selectionMode,
                      selected: selected.contains(entry.item.identity),
                      onOpen: () async {
                        final id = entry.item.identity;
                        if (selectionMode) {
                          toggleSelected(id);
                          return;
                        }
                        final returnOffset =
                            smartCollectionId != null &&
                                scrollController.hasClients
                            ? scrollController.offset
                            : null;
                        await openIndexedDetail(
                          context,
                          id,
                          routeName: smartCollectionId != null
                              ? 'smart-collection-media-detail'
                              : collectionId != null
                              ? 'manual-collection-media-detail'
                              : publicCategory == null
                              ? 'local-media-detail'
                              : 'public-media-detail',
                          additionalPathParameters: smartCollectionId != null
                              ? {'collectionId': smartCollectionId}
                              : collectionId != null
                              ? {'collectionId': collectionId}
                              : publicCategory == null
                              ? const {}
                              : {'category': publicCategory.name},
                        );
                        if (smartCollectionId != null) {
                          if (mounted &&
                              widget.smartCollectionId == smartCollectionId &&
                              returnOffset != null &&
                              scrollController.hasClients) {
                            scrollController.jumpTo(
                              returnOffset.clamp(
                                scrollController.position.minScrollExtent,
                                scrollController.position.maxScrollExtent,
                              ),
                            );
                          }
                        } else if (itemContext.mounted) {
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
                    return itemSource.kind.isRemoteVideoSource
                        ? EmbyVideoContextMenu(item: entry.item, child: card)
                        : itemSource.kind == MediaSourceKind.url
                        ? UrlVideoContextMenu(
                            item: entry.item,
                            currentCollectionId: collectionId,
                            child: card,
                          )
                        : LocalVideoContextMenu(
                            item: entry.item,
                            currentCollectionId: collectionId,
                            child: card,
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
}

/// Mirrors AppState.scanLocalSources: remote servers and URL rows are never
/// rescanned from a public category; an automatic file source participates in
/// every category because its indexed items are classified individually.
List<MediaSource> publicVideoScanSources(
  Iterable<MediaSource> sources,
  PublicVideoCategory category,
) => [
  for (final source in sources)
    if (source.kind.isDirectorySource &&
        (source.mediaType == category.mediaType ||
            source.mediaType == SourceMediaType.auto))
      source,
];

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
