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
