import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/source_icons.dart';
import '../application/emby_library_providers.dart';
import '../application/source_providers.dart';
import '../domain/emby_library.dart';

typedef LibraryBatchResult = ({String message, AppFeedbackKind kind});

/// Shared browsing state. Each page still owns its data loading and mutations.
mixin VideoLibraryPageState<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  final searchController = TextEditingController();
  final scrollController = ScrollController();
  final selected = <MediaIdentity>{};
  Future<void> _pendingSettingsSave = Future.value();
  VideoLibrarySettings? librarySettings;
  int pageGeneration = 0;
  bool selectionMode = false, batchBusy = false;
  Timer? _searchDebounce;

  void changeSettings(VideoLibrarySettings value, {bool persist = true});

  bool listView = false;
  double posterWidth = 170;

  SliverGridDelegateWithFixedCrossAxisCount libraryGrid(
    BuildContext context,
    double width,
  ) {
    final scaled = MediaQuery.textScalerOf(context);
    final minStride = (scaled.scale(15) * 6 + 44).clamp(
      posterWidth,
      double.infinity,
    );
    final columns = listView
        ? 1
        : ((width + 18) / minStride).floor().clamp(1, 100);
    final caption = scaled.scale(15) * 1.3 + scaled.scale(13) * 1.3 + 20;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: 18,
      mainAxisSpacing: listView ? 8 : 16,
      mainAxisExtent: listView
          ? (caption + 46).clamp(106, double.infinity)
          : (width - 18 * (columns - 1)) / columns * 1.5 + caption,
    );
  }

  Widget libraryViewControls() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        key: const ValueKey('library-view-toggle'),
        tooltip: listView ? '切换到海报墙' : '切换到列表',
        icon: Icon(
          listView ? Icons.grid_view_rounded : Icons.view_list_rounded,
          size: 20,
        ),
        onPressed: () => setState(() => listView = !listView),
      ),
      if (!listView)
        SizedBox(
          width: 122,
          child: Tooltip(
            message: '海报尺寸',
            child: Slider(
              key: const ValueKey('library-poster-size'),
              min: 134,
              max: 242,
              divisions: 9,
              value: posterWidth,
              semanticFormatterCallback: (value) => '海报尺寸 ${value.round()}',
              onChanged: (value) => setState(() => posterWidth = value),
            ),
          ),
        ),
    ],
  );

  Widget libraryRefinements(
    VideoLibrarySettings settings,
    Iterable<VideoLibraryEntry> entries, {
    Map<String, MediaSource> sources = const {},
  }) {
    final active = [
      if (settings.year != 0) '${settings.year}',
      if (settings.minimumScore != 0) '★ ${settings.minimumScore}+',
      if (settings.sourceId.isNotEmpty)
        sources[settings.sourceId]?.name ?? '来源',
    ];
    return PopupMenuButton<VideoLibrarySettings>(
      key: const ValueKey('library-refinements'),
      tooltip: active.isEmpty ? '更多筛选' : active.join(' · '),
      icon: Icon(
        Icons.tune_rounded,
        color: active.isEmpty ? null : Theme.of(context).colorScheme.primary,
      ),
      onSelected: (value) => changeSettings(value, persist: false),
      itemBuilder: (_) {
        final years = <int>{
          for (final entry in entries) ?entry.item.year,
        }.toList()..sort((a, b) => b.compareTo(a));
        final ids = {for (final entry in entries) entry.item.identity.sourceId}
            .where(sources.containsKey)
            .toList();
        PopupMenuEntry<VideoLibrarySettings> option(
          String title,
          bool checked,
          VideoLibrarySettings value,
        ) => CheckedPopupMenuItem(
          checked: checked,
          value: value,
          child: Text(title),
        );
        return [
          if (active.isNotEmpty)
            PopupMenuItem(
              value: settings.copyWith(year: 0, minimumScore: 0, sourceId: ''),
              child: const Text('清除附加筛选'),
            ),
          if (ids.length > 1 || settings.sourceId.isNotEmpty) ...[
            option(
              '全部来源',
              settings.sourceId.isEmpty,
              settings.copyWith(sourceId: ''),
            ),
            for (final id in ids)
              option(
                sources[id]!.name,
                settings.sourceId == id,
                settings.copyWith(sourceId: id),
              ),
            const PopupMenuDivider(),
          ],
          option(
            '全部评分',
            settings.minimumScore == 0,
            settings.copyWith(minimumScore: 0),
          ),
          for (final score in [9, 8, 7, 6])
            option(
              '★ $score 分及以上',
              settings.minimumScore == score,
              settings.copyWith(minimumScore: score),
            ),
          const PopupMenuDivider(),
          option('全部年份', settings.year == 0, settings.copyWith(year: 0)),
          for (final year in years)
            option(
              '$year 年',
              settings.year == year,
              settings.copyWith(year: year),
            ),
        ];
      },
    );
  }

  void resetSearch() {
    _searchDebounce?.cancel();
    searchController.clear();
  }

  void resetScroll() {
    if (scrollController.hasClients) scrollController.jumpTo(0);
  }

  void loadSettings(
    EmbyVideoDestination Function() destination, {
    required void Function(VideoLibrarySettings) onLoaded,
    required void Function(String) onError,
  }) {
    final generation = pageGeneration;
    final repository = ref.read(embyLibraryRepositoryProvider);
    unawaited(
      _pendingSettingsSave
          .then((_) => repository.settings(destination()))
          .then((value) {
            if (!mounted || generation != pageGeneration) return;
            setState(() {
              librarySettings = value;
              onLoaded(value);
            });
          })
          .catchError((Object error) {
            if (!mounted || generation != pageGeneration) return;
            setState(() => onError(sourceErrorMessage(error)));
          }),
    );
  }

  void saveSettings(
    EmbyVideoDestination destination,
    VideoLibrarySettings value,
  ) {
    final repository = ref.read(embyLibraryRepositoryProvider);
    _pendingSettingsSave = _pendingSettingsSave
        .then((_) => repository.saveSettings(destination, value))
        .catchError((Object _) {
          if (mounted) {
            showAppToast(context, '浏览设置保存失败，请重试。', kind: AppFeedbackKind.error);
          }
        });
  }

  void _commitSearch() {
    _searchDebounce?.cancel();
    if (librarySettings case final value?) {
      changeSettings(
        value.copyWith(search: searchController.text.trim()),
        persist: false,
      );
    }
  }

  Widget librarySearchField(
    String title,
    bool enabled,
    SourceSheetPalette palette, {
    required bool remote,
  }) {
    final tint = remote ? palette.secondary.withValues(alpha: .9) : null;
    return TextField(
      key: remote ? null : const ValueKey('local-library-search'),
      controller: searchController,
      enabled: enabled,
      textInputAction: remote ? null : TextInputAction.search,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: '搜索$title',
        isDense: true,
        prefixIcon: remote
            ? SourceLineIcon(
                SourceGlyph.search,
                size: 17,
                color: tint,
                lineWidth: 1.9,
              )
            : const Icon(Icons.search_rounded, size: 17),
        prefixIconColor: tint,
        suffixIconColor: tint,
        suffixIcon: searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清除搜索',
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () {
                  searchController.clear();
                  if (remote) {
                    clearSelection();
                    batchBusy = false;
                  }
                  _commitSearch();
                  if (!remote) setState(() {});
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
        _searchDebounce?.cancel();
        if (!remote && !searchController.value.composing.isCollapsed) return;
        _searchDebounce = Timer(
          Duration(milliseconds: remote ? 180 : 220),
          _commitSearch,
        );
      },
      onSubmitted: (_) => _commitSearch(),
    );
  }

  void clearSelection() {
    selected.clear();
    selectionMode = false;
  }

  void toggleSelectionMode() => setState(() {
    selectionMode = !selectionMode;
    if (!selectionMode) selected.clear();
  });

  void toggleSelected(MediaIdentity id) => setState(() {
    if (!selected.remove(id)) selected.add(id);
  });

  bool allSelected(List<VideoLibraryEntry>? entries) =>
      entries != null &&
      entries.isNotEmpty &&
      entries.every((e) => selected.contains(e.item.identity));

  void toggleVisibleSelection(List<VideoLibraryEntry>? entries) => setState(() {
    final visible =
        entries?.map((e) => e.item.identity).toSet() ?? <MediaIdentity>{};
    if (allSelected(entries)) {
      selected.removeAll(visible);
    } else {
      selected.addAll(visible);
    }
  });

  Future<void> batch(Future<String> Function(List<MediaIdentity>) work) =>
      runBatch(
        (ids) async =>
            (message: await work(ids), kind: AppFeedbackKind.success),
      );

  Future<void> runBatch(
    Future<LibraryBatchResult> Function(List<MediaIdentity>) work,
  ) async {
    if (batchBusy || selected.isEmpty) return;
    final ids = selected.toList();
    final startedIn = pageGeneration;
    setState(() => batchBusy = true);
    try {
      final result = await work(ids);
      if (mounted && startedIn == pageGeneration) {
        showAppToast(context, result.message, kind: result.kind);
      }
    } catch (error) {
      if (mounted && startedIn == pageGeneration) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted && startedIn == pageGeneration) {
        setState(() => batchBusy = false);
      }
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    scrollController.dispose();
    super.dispose();
  }
}
