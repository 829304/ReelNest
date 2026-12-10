import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../sources/application/source_providers.dart';
import '../../../ui/theme/design_tokens.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/widgets/scroll_hover_scope.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../../ui/widgets/video_library_page_header.dart';
import '../application/emby_music_providers.dart';
import '../application/music_providers.dart';
import '../domain/music_library.dart';
import 'music_artwork.dart';
import 'music_metadata_dialog.dart';
import 'music_playlists_page.dart';

Future<void> _clearRemoteMusicHistory(
  BuildContext context,
  WidgetRef ref,
  String sourceId,
  List<MusicTrack> tracks,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('清除播放记录？'),
      content: Text('将清除所选 ${tracks.length} 首歌曲的播放记录。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('清除记录'),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return;
  try {
    final failed = await ref
        .read(musicRepositoryProvider)
        .clearHistory(sourceId, tracks);
    if (context.mounted) {
      showAppToast(
        context,
        failed == 0 ? '播放记录已清除' : '本机记录已清除，$failed 首未同步到服务器。',
        kind: failed == 0 ? AppFeedbackKind.information : AppFeedbackKind.error,
      );
    }
  } catch (_) {
    if (context.mounted) {
      showAppToast(context, '清除播放记录失败，请重试。', kind: AppFeedbackKind.error);
    }
  }
}

class MusicLibraryPage extends ConsumerStatefulWidget {
  const MusicLibraryPage({
    required this.section,
    this.sourceId,
    this.onBackToVideo,
    super.key,
  });

  final MusicLibrarySection section;
  final String? sourceId;
  final VoidCallback? onBackToVideo;

  @override
  ConsumerState<MusicLibraryPage> createState() => _MusicLibraryPageState();
}

class _MusicLibraryPageState extends ConsumerState<MusicLibraryPage> {
  final _search = TextEditingController();
  MusicGroup? _group;
  (String, String)? _restoreGroupFocus;
  bool _scanning = false;
  bool _startingArtistRadio = false;

  @override
  void didUpdateWidget(covariant MusicLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section ||
        oldWidget.sourceId != widget.sourceId) {
      _group = null;
      _restoreGroupFocus = null;
      _search.clear();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _closeGroup() {
    final group = _group;
    if (group == null) return;
    setState(() {
      _restoreGroupFocus =
          FocusManager.instance.highlightMode == FocusHighlightMode.traditional
          ? _musicGroupKey(group, widget.section == MusicLibrarySection.artists)
          : null;
      _group = null;
    });
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final sources = await ref
          .read(sourceRepositoryProvider)
          .sources(includeCounts: false);
      final hasMusicSource = sources.any(
        (source) =>
            (widget.sourceId == null || source.id == widget.sourceId) &&
            source.kind.isDirectorySource &&
            (source.mediaType == SourceMediaType.music ||
                source.mediaType == SourceMediaType.auto),
      );
      if (!hasMusicSource) {
        if (mounted) {
          context.go('/sources');
          showAppToast(context, '请先添加包含音频的本地或网络媒体源。');
        }
        return;
      }
      await ref.read(musicScanActionProvider)(sourceId: widget.sourceId);
      ref.invalidate(musicLibraryProvider);
      if (mounted) showAppToast(context, '音乐库扫描已完成');
    } catch (error) {
      if (!mounted) return;
      showAppToast(
        context,
        error is SourceFailure ? error.message : '扫描失败，请重试。',
        kind: AppFeedbackKind.error,
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _play(
    MusicTrack track,
    List<MusicTrack> queue, {
    bool forceQueue = true,
  }) {
    final playback = ref.read(musicPlaybackProvider);
    final alreadyQueued = playback.queue.any(
      (item) => item.identity == track.identity,
    );
    unawaited(
      ref
          .read(musicPlaybackProvider.notifier)
          .play(track, queue: !forceQueue && alreadyQueued ? null : queue),
    );
  }

  Future<void> _startArtistRadio(String artist) async {
    if (_startingArtistRadio) return;
    setState(() => _startingArtistRadio = true);
    try {
      await ref.read(musicPlaybackProvider.notifier).startArtistRadio(artist);
    } catch (error) {
      if (!mounted) return;
      showAppToast(
        context,
        error is SourceFailure ? error.message : '无法开始艺人电台，请重试。',
        kind: AppFeedbackKind.error,
      );
    } finally {
      if (mounted) setState(() => _startingArtistRadio = false);
    }
  }

  String? _radioArtist(MusicLibrarySnapshot? snapshot) {
    final artist = _group?.title;
    if (widget.section != MusicLibrarySection.artists ||
        artist == null ||
        snapshot == null) {
      return null;
    }
    final normalized = artist.trim().toLowerCase();
    final group = snapshot.artists
        .where((item) => item.title == artist)
        .firstOrNull;
    final canSeed =
        group?.tracks.any(
          (track) =>
              !track.remote && track.artist?.trim().toLowerCase() == normalized,
        ) ==
        true;
    return canSeed ? artist : null;
  }

  MusicLibrarySnapshot? _scope(MusicLibrarySnapshot? snapshot) {
    if (snapshot == null || widget.sourceId == null) return snapshot;
    return MusicLibrarySnapshot(
      snapshot.tracks.where(
        (track) => track.identity.sourceId == widget.sourceId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final library = ref.watch(musicLibraryProvider);
    final snapshot = _scope(library.value);
    final artist = _radioArtist(snapshot);
    final hasPlayer = ref.watch(
      musicPlaybackProvider.select((state) => state.current != null),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_group != null) {
            _closeGroup();
          } else {
            widget.onBackToVideo?.call();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: palette.page,
          child: ScrollHoverScope(
            child: CustomScrollView(
              key: PageStorageKey((
                'music',
                widget.sourceId,
                widget.section,
                _group?.title,
                _group?.subtitle,
              )),
              primary: false,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.pageHorizontal,
                    DesignTokens.pageVertical,
                    DesignTokens.pageHorizontal,
                    hasPlayer ? 112 : 30,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverList.list(
                        children: [
                          _header(snapshot, palette),
                          const SizedBox(height: DesignTokens.headerToControls),
                          if (artist != null) ...[
                            Align(
                              alignment: Alignment.centerLeft,
                              child: SourceSheetButton(
                                key: const ValueKey('music-start-artist-radio'),
                                label: '艺人电台',
                                icon: const Icon(Icons.radio_rounded),
                                prominent: true,
                                onPressed: _startingArtistRadio
                                    ? null
                                    : () =>
                                          unawaited(_startArtistRadio(artist)),
                              ),
                            ),
                            const SizedBox(
                              height: DesignTokens.headerToControls,
                            ),
                          ],
                        ],
                      ),
                      library.when(
                        loading: () => SliverToBoxAdapter(
                          child: LibraryLoadingPanel(
                            key: const ValueKey('music-loading'),
                            palette: palette,
                            title: '正在读取音乐库',
                            subtitle: '正在整理歌曲、专辑与艺术家',
                            icon: Icons.library_music_outlined,
                          ),
                        ),
                        error: (_, _) => SliverToBoxAdapter(
                          child: LibraryStatusPanel(
                            key: const ValueKey('music-error'),
                            palette: palette,
                            icon: Icons.music_off_outlined,
                            title: '无法读取音乐库',
                            message: '请检查媒体源是否在线，或重新扫描后再试。',
                            actionLabel: '重试',
                            onAction: () =>
                                ref.invalidate(musicLibraryProvider),
                          ),
                        ),
                        data: (data) =>
                            _body(snapshot ?? _scope(data)!, palette),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(MusicLibrarySnapshot? snapshot, SourceSheetPalette palette) {
    final count =
        _group?.tracks.length ??
        switch (widget.section) {
          MusicLibrarySection.songs => snapshot?.tracks.length ?? 0,
          MusicLibrarySection.albums => snapshot?.albums.length ?? 0,
          MusicLibrarySection.artists => snapshot?.artists.length ?? 0,
          MusicLibrarySection.recent => snapshot?.recent.length ?? 0,
        };
    return VideoLibraryPageHeader(
      title: _group?.title ?? widget.section.label,
      subtitle: _group == null
          ? '浏览和播放音乐 · $count 项'
          : '${_group!.subtitle} · $count 首歌曲',
      leading: _MusicTitleIcon(section: widget.section),
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_group == null && widget.onBackToVideo != null) ...[
            SourceSheetButton(
              key: const ValueKey('music-back-to-video'),
              label: '返回视频',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: widget.onBackToVideo,
              outlined: true,
            ),
            const SizedBox(width: 8),
          ],
          if (_group != null) ...[
            SourceSheetButton(
              label: '返回',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: _closeGroup,
              outlined: true,
            ),
            const SizedBox(width: 8),
            SourceSheetButton(
              label: '添加到歌单',
              icon: const Icon(Icons.playlist_add),
              onPressed: () => addToMusicPlaylist(context, _group!.tracks),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 230,
            child: TextField(
              key: const ValueKey('music-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 13),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索${_group?.title ?? widget.section.label}',
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 17),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除搜索',
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () {
                          _search.clear();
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
            ),
          ),
          const SizedBox(width: 8),
          SourceSheetButton(
            key: const ValueKey('music-scan'),
            label: _scanning ? '扫描中' : '扫描',
            icon: _scanning
                ? const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            prominent: true,
            onPressed: _scanning ? null : () => unawaited(_scan()),
          ),
        ],
      ),
    );
  }

  Widget _body(MusicLibrarySnapshot snapshot, SourceSheetPalette palette) {
    final query = _search.text.trim().toLowerCase();
    if (_group case final group?) {
      final currentGroups = widget.section == MusicLibrarySection.artists
          ? snapshot.artists
          : snapshot.albums;
      final current = currentGroups
          .where(
            (item) =>
                item.title == group.title &&
                (widget.section == MusicLibrarySection.artists ||
                    item.subtitle == group.subtitle),
          )
          .firstOrNull;
      final queue = current?.tracks ?? const <MusicTrack>[];
      return _tracksPanel(
        _filterTracks(queue, query),
        queue,
        palette,
        forceQueue: true,
      );
    }
    return switch (widget.section) {
      MusicLibrarySection.songs => _tracksPanel(
        _filterTracks(snapshot.tracks, query),
        snapshot.tracks,
        palette,
        forceQueue: false,
      ),
      MusicLibrarySection.recent => _tracksPanel(
        _filterTracks(snapshot.recent, query),
        snapshot.recent,
        palette,
        forceQueue: false,
      ),
      MusicLibrarySection.albums => _groupsGrid(
        _filterGroups(snapshot.albums, query),
        palette,
        artists: false,
      ),
      MusicLibrarySection.artists => _groupsGrid(
        _filterGroups(snapshot.artists, query),
        palette,
        artists: true,
      ),
    };
  }

  List<MusicTrack> _filterTracks(List<MusicTrack> tracks, String query) =>
      query.isEmpty
      ? tracks
      : tracks
            .where(
              (track) =>
                  track.title.toLowerCase().contains(query) ||
                  track.displayArtist.toLowerCase().contains(query) ||
                  track.displayAlbum.toLowerCase().contains(query),
            )
            .toList(growable: false);

  List<MusicGroup> _filterGroups(List<MusicGroup> groups, String query) =>
      query.isEmpty
      ? groups
      : groups
            .where(
              (group) =>
                  group.title.toLowerCase().contains(query) ||
                  group.subtitle.toLowerCase().contains(query),
            )
            .toList(growable: false);

  Widget _tracksPanel(
    List<MusicTrack> tracks,
    List<MusicTrack> queue,
    SourceSheetPalette palette, {
    required bool forceQueue,
  }) {
    if (tracks.isEmpty) {
      return SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: const ValueKey('music-empty'),
          palette: palette,
          icon: _search.text.isEmpty
              ? Icons.library_music_outlined
              : Icons.search_off_rounded,
          title: _search.text.isEmpty ? '还没有音乐' : '没有匹配的歌曲',
          message: _search.text.isEmpty
              ? '添加或扫描包含音频的媒体源后，歌曲会显示在这里。'
              : '请尝试其他曲名、艺术家或专辑名。',
          actionLabel: _search.text.isEmpty ? '扫描音乐库' : null,
          onAction: _search.text.isEmpty ? () => unawaited(_scan()) : null,
        ),
      );
    }
    return _MusicTrackTable(
      key: const ValueKey('music-track-list'),
      tracks: tracks,
      palette: palette,
      onPlay: (track) => _play(track, queue, forceQueue: forceQueue),
    );
  }

  Widget _groupsGrid(
    List<MusicGroup> groups,
    SourceSheetPalette palette, {
    required bool artists,
  }) {
    if (groups.isEmpty) {
      return SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: const ValueKey('music-empty'),
          palette: palette,
          icon: artists ? Icons.person_outline : Icons.album_outlined,
          title: _search.text.isEmpty
              ? (artists ? '还没有艺术家' : '还没有专辑')
              : '没有匹配结果',
          message: _search.text.isEmpty ? '扫描音乐库后，这里会按音频标签自动整理。' : '请尝试其他关键词。',
        ),
      );
    }
    return _MusicGroupsSliver(
      key: ValueKey(artists ? 'music-artist-grid' : 'music-album-grid'),
      groups: groups,
      palette: palette,
      artists: artists,
      restoreFocus: _restoreGroupFocus,
      onFocusRestored: () => _restoreGroupFocus = null,
      onOpen: (group) => setState(() => _group = group),
      onPlay: (group) => _play(group.tracks.first, group.tracks),
    );
  }
}

enum _RemoteMusicSort {
  title,
  artist,
  album,
  mostPlayed,
  recent,
  duration,
  workCount,
}

extension on _RemoteMusicSort {
  String label(MusicLibrarySection section) => switch (this) {
    _RemoteMusicSort.title => switch (section) {
      MusicLibrarySection.albums => '专辑名称',
      MusicLibrarySection.artists => '艺术家名称',
      _ => '歌曲名称',
    },
    _RemoteMusicSort.artist => '艺术家',
    _RemoteMusicSort.album => '专辑',
    _RemoteMusicSort.mostPlayed => '播放次数',
    _RemoteMusicSort.recent => '最近播放',
    _RemoteMusicSort.duration => '时长',
    _RemoteMusicSort.workCount => '作品数量',
  };
}

/// Flutter translation of MediaLib's `RemoteMusicLibraryView`.
///
/// It keeps one source-scoped page with four internal projections and reuses
/// the local music rows, collection cards and global music playback queue.
class EmbyMusicLibraryPage extends ConsumerStatefulWidget {
  const EmbyMusicLibraryPage({
    required this.sourceId,
    this.initialSection = MusicLibrarySection.songs,
    super.key,
  });

  final String sourceId;
  final MusicLibrarySection initialSection;

  @override
  ConsumerState<EmbyMusicLibraryPage> createState() =>
      _EmbyMusicLibraryPageState();
}

class _EmbyMusicLibraryPageState extends ConsumerState<EmbyMusicLibraryPage> {
  final _search = TextEditingController();
  late MusicLibrarySection _section = widget.initialSection;
  MusicGroup? _group;
  (String, String)? _restoreGroupFocus;
  _RemoteMusicSort _sort = _RemoteMusicSort.title;
  bool _reverse = false;
  bool _scanning = false;

  @override
  void didUpdateWidget(covariant EmbyMusicLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sourceId != oldWidget.sourceId ||
        widget.initialSection != oldWidget.initialSection) {
      _section = widget.initialSection;
      _group = null;
      _restoreGroupFocus = null;
      if (!_sorts.contains(_sort)) {
        _sort = _RemoteMusicSort.title;
        _reverse = false;
      }
    }
  }

  void _closeGroup() {
    final group = _group;
    if (group == null) return;
    setState(() {
      _restoreGroupFocus =
          FocusManager.instance.highlightMode == FocusHighlightMode.traditional
          ? _musicGroupKey(group, _section == MusicLibrarySection.artists)
          : null;
      _group = null;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_RemoteMusicSort> get _sorts => switch (_section) {
    MusicLibrarySection.songs || MusicLibrarySection.recent => const [
      _RemoteMusicSort.title,
      _RemoteMusicSort.artist,
      _RemoteMusicSort.album,
      _RemoteMusicSort.mostPlayed,
      _RemoteMusicSort.recent,
      _RemoteMusicSort.duration,
    ],
    MusicLibrarySection.albums => const [
      _RemoteMusicSort.title,
      _RemoteMusicSort.artist,
      _RemoteMusicSort.recent,
      _RemoteMusicSort.mostPlayed,
    ],
    MusicLibrarySection.artists => const [
      _RemoteMusicSort.title,
      _RemoteMusicSort.workCount,
      _RemoteMusicSort.mostPlayed,
    ],
  };

  void _selectSection(MusicLibrarySection section) {
    if (_section == section) return;
    setState(() {
      _section = section;
      _group = null;
      _restoreGroupFocus = null;
      if (!_sorts.contains(_sort)) {
        _sort = _RemoteMusicSort.title;
        _reverse = false;
      }
    });
  }

  void _selectSort(_RemoteMusicSort value) {
    setState(() {
      if (_sort == value) {
        _reverse = !_reverse;
      } else {
        _sort = value;
        _reverse = false;
      }
    });
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      await ref.read(embyMusicScanActionProvider)(widget.sourceId);
      ref.invalidate(embyMusicImportProvider(widget.sourceId));
      ref.invalidate(embyMusicLibraryProvider(widget.sourceId));
      ref.invalidate(embyMusicAvailableProvider(widget.sourceId));
      if (mounted) showAppToast(context, '远程音乐同步已完成');
    } catch (error) {
      if (!mounted) return;
      showAppToast(
        context,
        error is SourceFailure ? error.message : '远程音乐同步失败，请重试。',
        kind: AppFeedbackKind.error,
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _play(
    MusicTrack track,
    List<MusicTrack> queue, {
    required bool forceQueue,
  }) {
    final playback = ref.read(musicPlaybackProvider);
    final alreadyQueued = playback.queue.any(
      (item) => item.identity == track.identity,
    );
    unawaited(
      ref
          .read(musicPlaybackProvider.notifier)
          .play(track, queue: !forceQueue && alreadyQueued ? null : queue),
    );
  }

  void _retry() {
    ref.invalidate(embyMusicImportProvider(widget.sourceId));
    ref.invalidate(embyMusicLibraryProvider(widget.sourceId));
  }

  String _sourceName() {
    final sources = ref.watch(sidebarSourcesProvider).asData?.value;
    if (sources != null) {
      for (final source in sources) {
        if (source.id == widget.sourceId) return source.name;
      }
    }
    return '远程媒体库';
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final library = ref.watch(embyMusicLibraryProvider(widget.sourceId));
    final importing = ref.watch(embyMusicImportProvider(widget.sourceId));
    final hasPlayer = ref.watch(
      musicPlaybackProvider.select((state) => state.current != null),
    );
    ref.listen(embyMusicImportProvider(widget.sourceId), (previous, next) {
      if (previous?.isLoading == true && next.hasValue) {
        ref.invalidate(embyMusicLibraryProvider(widget.sourceId));
      }
    });
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          _closeGroup();
        },
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: palette.page,
          child: ScrollHoverScope(
            child: CustomScrollView(
              key: PageStorageKey((
                'remote-music',
                widget.sourceId,
                _section,
                _group?.title,
                _group?.subtitle,
              )),
              primary: false,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.pageHorizontal,
                    DesignTokens.pageVertical,
                    DesignTokens.pageHorizontal,
                    hasPlayer ? 112 : 30,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverList.list(
                        children: [
                          _header(library.value, importing, palette),
                          const SizedBox(height: DesignTokens.headerToControls),
                          if (_group == null) ...[
                            _controlBar(palette),
                            const SizedBox(
                              height: DesignTokens.headerToControls,
                            ),
                          ],
                        ],
                      ),
                      _content(library, importing, palette),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    MusicLibrarySnapshot? snapshot,
    AsyncValue<void> importing,
    SourceSheetPalette palette,
  ) {
    final count = _group?.tracks.length ?? _itemCount(snapshot);
    final unit = switch (_section) {
      MusicLibrarySection.songs || MusicLibrarySection.recent => '首',
      MusicLibrarySection.albums => '张',
      MusicLibrarySection.artists => '位',
    };
    return VideoLibraryPageHeader(
      title: _group?.title ?? '音乐',
      subtitle: _group == null
          ? '${_sourceName()} · $count $unit${importing.isLoading && count > 0 ? ' · 正在补齐' : ''}'
          : '${_group!.subtitle} · $count 首歌曲',
      leading: const _MusicTitleIcon(section: MusicLibrarySection.songs),
      actions: _group != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SourceSheetButton(
                  key: const ValueKey('emby-music-back'),
                  label: '返回',
                  icon: const Icon(Icons.chevron_left_rounded),
                  outlined: true,
                  onPressed: _closeGroup,
                ),
                const SizedBox(width: 8),
                SourceSheetButton(
                  key: const ValueKey('emby-music-play-all'),
                  label: '播放全部',
                  icon: const Icon(Icons.play_arrow_rounded),
                  prominent: true,
                  onPressed: _group!.tracks.isEmpty
                      ? null
                      : () => _play(
                          _group!.tracks.first,
                          _group!.tracks,
                          forceQueue: true,
                        ),
                ),
                const SizedBox(width: 8),
                SourceSheetButton(
                  label: '添加到歌单',
                  icon: const Icon(Icons.playlist_add),
                  onPressed: () => addToMusicPlaylist(context, _group!.tracks),
                ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 226,
                  child: TextField(
                    key: const ValueKey('emby-music-search'),
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 13),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: '搜索音乐',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded, size: 17),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除搜索',
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () {
                                _search.clear();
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
                  ),
                ),
                const SizedBox(width: 8),
                SourceSheetButton(
                  key: const ValueKey('emby-music-scan'),
                  label: _scanning ? '同步中' : '扫描',
                  icon: _scanning
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  prominent: true,
                  onPressed: _scanning ? null : () => unawaited(_scan()),
                ),
                if (_section == MusicLibrarySection.recent &&
                    snapshot != null) ...[
                  const SizedBox(width: 8),
                  SourceSheetButton(
                    label: '清除记录',
                    icon: const Icon(Icons.history_toggle_off),
                    outlined: true,
                    onPressed: count == 0
                        ? null
                        : () => unawaited(
                            _clearRemoteMusicHistory(
                              context,
                              ref,
                              widget.sourceId,
                              _sortTracks(snapshot.recent),
                            ),
                          ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _controlBar(SourceSheetPalette palette) => Container(
    key: const ValueKey('emby-music-control-bar'),
    width: double.infinity,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: palette.card,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: palette.border, width: .8),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final tabs = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final section in MusicLibrarySection.values) ...[
                _RemoteMusicTabButton(
                  section: section,
                  selected: _section == section,
                  palette: palette,
                  onPressed: () => _selectSection(section),
                ),
                if (section != MusicLibrarySection.values.last)
                  const SizedBox(width: 6),
              ],
            ],
          ),
        );
        final sort = AppMenuControl<_RemoteMusicSort>(
          key: const ValueKey('emby-music-sort'),
          value: _sort,
          label: '${_sort.label(_section)} · ${_reverse ? '降序' : '升序'}',
          values: _sorts,
          itemLabel: (value) => value.label(_section),
          onSelected: _selectSort,
          minWidth: 124,
        );
        if (constraints.maxWidth < 680) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tabs,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: sort),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: tabs),
            const SizedBox(width: 12),
            sort,
          ],
        );
      },
    ),
  );

  Widget _content(
    AsyncValue<MusicLibrarySnapshot> library,
    AsyncValue<void> importing,
    SourceSheetPalette palette,
  ) {
    final snapshot = library.value;
    if (snapshot != null &&
        (snapshot.tracks.isNotEmpty ||
            (!importing.isLoading && !importing.hasError))) {
      return KeyedSubtree(
        key: ValueKey('emby-music-${_section.name}-${_group?.title ?? 'root'}'),
        child: _body(snapshot, palette),
      );
    }
    if (library.hasError || importing.hasError) {
      return SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: const ValueKey('emby-music-error'),
          palette: palette,
          icon: Icons.music_off_outlined,
          title: '无法读取远程音乐库',
          message: '请检查服务器连接，或稍后重试。',
          actionLabel: '重试',
          onAction: _retry,
        ),
      );
    }
    return SliverToBoxAdapter(
      child: LibraryLoadingPanel(
        key: const ValueKey('emby-music-loading'),
        palette: palette,
        title: '正在读取远程音乐库',
        subtitle: '正在同步歌曲、专辑与艺术家',
        icon: Icons.library_music_outlined,
      ),
    );
  }

  Widget _body(MusicLibrarySnapshot snapshot, SourceSheetPalette palette) {
    if (_group case final group?) {
      final currentGroups = _section == MusicLibrarySection.artists
          ? snapshot.artists
          : snapshot.albums;
      final current = currentGroups
          .where(
            (item) =>
                item.title == group.title &&
                (_section == MusicLibrarySection.artists ||
                    item.subtitle == group.subtitle),
          )
          .firstOrNull;
      final queue = current?.tracks ?? const <MusicTrack>[];
      return _remoteTracksPanel(
        _sortTracks(queue),
        queue,
        palette,
        forceQueue: true,
      );
    }
    return switch (_section) {
      MusicLibrarySection.songs => _remoteTracksPanel(
        _sortTracks(snapshot.tracks),
        snapshot.tracks,
        palette,
        forceQueue: false,
      ),
      MusicLibrarySection.recent => _remoteTracksPanel(
        _sortTracks(snapshot.recent),
        snapshot.recent,
        palette,
        forceQueue: false,
      ),
      MusicLibrarySection.albums => _remoteGroupsGrid(
        _sortGroups(snapshot.albums),
        palette,
        artists: false,
      ),
      MusicLibrarySection.artists => _remoteGroupsGrid(
        _sortGroups(snapshot.artists),
        palette,
        artists: true,
      ),
    };
  }

  int _itemCount(MusicLibrarySnapshot? snapshot) {
    if (snapshot == null) return 0;
    return switch (_section) {
      MusicLibrarySection.songs => _sortTracks(snapshot.tracks).length,
      MusicLibrarySection.recent => _sortTracks(snapshot.recent).length,
      MusicLibrarySection.albums => _sortGroups(snapshot.albums).length,
      MusicLibrarySection.artists => _sortGroups(snapshot.artists).length,
    };
  }

  List<MusicTrack> _sortTracks(List<MusicTrack> source) {
    final query = _search.text.trim().toLowerCase();
    final tracks = source
        .where(
          (track) =>
              query.isEmpty ||
              track.title.toLowerCase().contains(query) ||
              track.displayArtist.toLowerCase().contains(query) ||
              track.displayAlbum.toLowerCase().contains(query),
        )
        .toList(growable: false);
    int compare(MusicTrack a, MusicTrack b) {
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      final result = switch (_sort) {
        _RemoteMusicSort.artist => a.displayArtist.toLowerCase().compareTo(
          b.displayArtist.toLowerCase(),
        ),
        _RemoteMusicSort.album => a.displayAlbum.toLowerCase().compareTo(
          b.displayAlbum.toLowerCase(),
        ),
        _RemoteMusicSort.mostPlayed => a.playCount.compareTo(b.playCount),
        _RemoteMusicSort.recent => (a.lastPlayedAt ?? epoch).compareTo(
          b.lastPlayedAt ?? epoch,
        ),
        _RemoteMusicSort.duration => (a.duration ?? Duration.zero).compareTo(
          b.duration ?? Duration.zero,
        ),
        _ => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      };
      final stable = result != 0
          ? result
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      return _reverse ? -stable : stable;
    }

    return tracks..sort(compare);
  }

  List<MusicGroup> _sortGroups(List<MusicGroup> source) {
    final query = _search.text.trim().toLowerCase();
    final groups = source
        .where(
          (group) =>
              query.isEmpty ||
              group.title.toLowerCase().contains(query) ||
              group.subtitle.toLowerCase().contains(query),
        )
        .toList(growable: false);
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    DateTime recent(MusicGroup group) => group.tracks
        .map((track) => track.lastPlayedAt ?? epoch)
        .fold(epoch, (value, item) => item.isAfter(value) ? item : value);
    int plays(MusicGroup group) =>
        group.tracks.fold(0, (value, track) => value + track.playCount);
    int compare(MusicGroup a, MusicGroup b) {
      final result = switch (_sort) {
        _RemoteMusicSort.artist => a.subtitle.toLowerCase().compareTo(
          b.subtitle.toLowerCase(),
        ),
        _RemoteMusicSort.recent => recent(a).compareTo(recent(b)),
        _RemoteMusicSort.mostPlayed => plays(a).compareTo(plays(b)),
        _RemoteMusicSort.workCount => a.tracks.length.compareTo(
          b.tracks.length,
        ),
        _ => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      };
      final stable = result != 0
          ? result
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      return _reverse ? -stable : stable;
    }

    return groups..sort(compare);
  }

  Widget _remoteTracksPanel(
    List<MusicTrack> tracks,
    List<MusicTrack> queue,
    SourceSheetPalette palette, {
    required bool forceQueue,
  }) {
    if (tracks.isEmpty) {
      final searching = _search.text.trim().isNotEmpty;
      final recent = _section == MusicLibrarySection.recent;
      return SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: const ValueKey('emby-music-empty'),
          palette: palette,
          icon: searching
              ? Icons.search_off_rounded
              : recent
              ? Icons.history_rounded
              : Icons.library_music_outlined,
          title: searching
              ? '没有匹配的歌曲'
              : recent
              ? '还没有播放记录'
              : '还没有音乐',
          message: searching ? '请尝试其他曲名、艺术家或专辑名。' : '扫描后，该来源的音乐会归类到这里。',
        ),
      );
    }
    return _MusicTrackTable(
      key: const ValueKey('emby-music-track-list'),
      tracks: tracks,
      palette: palette,
      onPlay: (track) => _play(track, queue, forceQueue: forceQueue),
    );
  }

  Widget _remoteGroupsGrid(
    List<MusicGroup> groups,
    SourceSheetPalette palette, {
    required bool artists,
  }) {
    if (groups.isEmpty) {
      final searching = _search.text.trim().isNotEmpty;
      return SliverToBoxAdapter(
        child: LibraryStatusPanel(
          key: const ValueKey('emby-music-empty'),
          palette: palette,
          icon: searching
              ? Icons.search_off_rounded
              : artists
              ? Icons.person_outline
              : Icons.album_outlined,
          title: searching ? '没有匹配结果' : (artists ? '暂无艺术家' : '暂无专辑'),
          message: searching ? '请尝试其他关键词。' : '扫描后，该来源的音乐会归类到这里。',
        ),
      );
    }
    return _MusicGroupsSliver(
      key: ValueKey(
        artists ? 'emby-music-artist-grid' : 'emby-music-album-grid',
      ),
      groups: groups,
      artists: artists,
      palette: palette,
      restoreFocus: _restoreGroupFocus,
      onFocusRestored: () => _restoreGroupFocus = null,
      onOpen: (group) => setState(() => _group = group),
      onPlay: (group) =>
          _play(group.tracks.first, group.tracks, forceQueue: true),
    );
  }
}

class _RemoteMusicTabButton extends StatelessWidget {
  const _RemoteMusicTabButton({
    required this.section,
    required this.selected,
    required this.palette,
    required this.onPressed,
  });

  final MusicLibrarySection section;
  final bool selected;
  final SourceSheetPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected
          ? palette.selectedTint.withValues(alpha: .13)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('emby-music-tab-${section.name}'),
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? palette.selectedTint.withValues(alpha: .38)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                switch (section) {
                  MusicLibrarySection.songs => Icons.music_note_rounded,
                  MusicLibrarySection.albums => Icons.layers_outlined,
                  MusicLibrarySection.artists => Icons.people_outline_rounded,
                  MusicLibrarySection.recent => Icons.history_rounded,
                },
                size: 16,
                color: selected ? palette.selectedTint : palette.secondary,
              ),
              const SizedBox(width: 7),
              Text(
                section.label,
                style: TextStyle(
                  color: selected ? palette.selectedTint : palette.menuText,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _MusicTrackTable extends StatelessWidget {
  const _MusicTrackTable({
    required this.tracks,
    required this.palette,
    required this.onPlay,
    super.key,
  });

  final List<MusicTrack> tracks;
  final SourceSheetPalette palette;
  final ValueChanged<MusicTrack> onPlay;

  @override
  Widget build(BuildContext context) {
    late final indexes = {
      for (var i = 0; i < tracks.length; i++) tracks[i].identity: i,
    };
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.border, width: .8),
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          PinnedHeaderSliver(child: _TrackHeader(palette: palette)),
          SliverFixedExtentList.builder(
            itemExtent: 66,
            itemCount: tracks.length,
            findChildIndexCallback: (key) =>
                indexes[(key as ValueKey<MediaIdentity>).value],
            itemBuilder: (context, index) {
              final track = tracks[index];
              return _TrackRow(
                key: ValueKey(track.identity),
                track: track,
                palette: palette,
                divider: index + 1 < tracks.length,
                onPlay: () => onPlay(track),
              );
            },
          ),
        ],
      ),
    );
  }
}

(String, String) _musicGroupKey(MusicGroup group, bool artists) =>
    (group.title, artists ? '' : group.subtitle);

class _MusicGroupsSliver extends StatelessWidget {
  const _MusicGroupsSliver({
    required this.groups,
    required this.palette,
    required this.artists,
    required this.onOpen,
    required this.onPlay,
    required this.restoreFocus,
    required this.onFocusRestored,
    super.key,
  });

  final List<MusicGroup> groups;
  final SourceSheetPalette palette;
  final bool artists;
  final ValueChanged<MusicGroup> onOpen, onPlay;
  final (String, String)? restoreFocus;
  final VoidCallback onFocusRestored;

  (String, String) _key(MusicGroup group) => _musicGroupKey(group, artists);

  @override
  Widget build(BuildContext context) {
    late final indexes = {
      for (var i = 0; i < groups.length; i++) _key(groups[i]): i,
    };
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.crossAxisExtent / (artists ? 128 : 220))
            .floor()
            .clamp(1, artists ? 6 : 4);
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 20,
            mainAxisSpacing: 20,
            childAspectRatio: artists ? .82 : .78,
          ),
          itemCount: groups.length,
          findChildIndexCallback: (key) =>
              indexes[(key as ValueKey<(String, String)>).value],
          itemBuilder: (context, index) {
            final group = groups[index];
            return _MusicGroupCard(
              key: ValueKey(_key(group)),
              group: group,
              palette: palette,
              circular: artists,
              restoreFocus: restoreFocus == _key(group)
                  ? onFocusRestored
                  : null,
              onOpen: () => onOpen(group),
              onPlay: () => onPlay(group),
            );
          },
        );
      },
    );
  }
}

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({required this.palette});
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 720;
      return Container(
        height: 39,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            palette.control.withValues(alpha: .82),
            palette.card,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: Row(
          children: [
            const SizedBox(width: 54),
            const Expanded(child: Text('标题')),
            if (!compact) ...[
              const SizedBox(width: 150, child: Text('艺术家')),
              const SizedBox(width: 170, child: Text('专辑')),
            ],
            const SizedBox(width: 58, child: Text('时长')),
            const SizedBox(width: 34),
          ],
        ),
      );
    },
  );
}

class _TrackRow extends ConsumerStatefulWidget {
  const _TrackRow({
    required this.track,
    required this.palette,
    required this.divider,
    required this.onPlay,
    super.key,
  });
  final MusicTrack track;
  final SourceSheetPalette palette;
  final bool divider;
  final VoidCallback onPlay;

  @override
  ConsumerState<_TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends ConsumerState<_TrackRow> {
  bool _hover = false;
  bool _focused = false;

  Future<void> _select(String action) async {
    final track = widget.track;
    try {
      switch (action) {
        case 'favorite':
          await ref
              .read(musicRepositoryProvider)
              .setFavorite(track, !track.favorite);
        case 'playlist':
          await addToMusicPlaylist(context, [track]);
        case 'metadata':
          await showMusicMetadataDialog(context, track);
        case 'history':
          await _clearRemoteMusicHistory(
            context,
            ref,
            track.identity.sourceId,
            [track],
          );
        case 'play-next':
          await ref.read(musicPlaybackProvider.notifier).playNext(track);
        case 'queue':
          await ref.read(musicPlaybackProvider.notifier).addToQueue(track);
        case 'radio':
          if (!track.remote) {
            await ref.read(musicPlaybackProvider.notifier).startRadio(track);
          }
      }
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          error is SourceFailure ? error.message : '歌曲操作失败，请重试。',
          kind: AppFeedbackKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = widget.track.identity;
    final selected = ref.watch(
      musicPlaybackProvider.select(
        (state) => state.current?.identity == identity,
      ),
    );
    final suppressed = ScrollHoverScope.suppressed(context);
    final hovered = _hover && !suppressed;
    return Semantics(
      button: true,
      selected: selected,
      label: '${widget.track.title}，${widget.track.displayArtist}',
      child: Material(
        color: selected
            ? widget.palette.selectedTint.withValues(alpha: .10)
            : hovered
            ? widget.palette.control.withValues(alpha: .72)
            : Colors.transparent,
        child: InkWell(
          onTap: widget.onPlay,
          onHover: (value) => setState(() => _hover = value),
          onFocusChange: (value) => setState(() => _focused = value),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: Container(
            height: 66,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: _focused
                  ? Border.all(color: widget.palette.selectedTint)
                  : widget.divider
                  ? Border(bottom: BorderSide(color: widget.palette.border))
                  : null,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 720;
                return Row(
                  children: [
                    SizedBox.square(
                      dimension: 42,
                      child: MusicTrackArtwork(
                        track: widget.track,
                        borderRadius: 8,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected
                                  ? widget.palette.selectedTint
                                  : widget.palette.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (compact) ...[
                            const SizedBox(height: 3),
                            Text(
                              widget.track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.palette.secondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!compact) ...[
                      SizedBox(
                        width: 150,
                        child: Text(
                          widget.track.displayArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: Text(
                          widget.track.displayAlbum,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    SizedBox(
                      width: 58,
                      child: Text(
                        _duration(widget.track.duration),
                        style: TextStyle(color: widget.palette.secondary),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      child: PopupMenuButton<String>(
                        tooltip: '歌曲操作',
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          selected
                              ? Icons.graphic_eq_rounded
                              : widget.track.favorite
                              ? Icons.favorite
                              : Icons.more_horiz,
                          size: 18,
                          color: selected || widget.track.favorite || hovered
                              ? widget.palette.selectedTint
                              : widget.palette.secondary,
                        ),
                        onSelected: _select,
                        itemBuilder: (_) => [
                          if (!widget.track.remote)
                            const PopupMenuItem(
                              value: 'radio',
                              child: Text('开始电台'),
                            ),
                          const PopupMenuItem(
                            value: 'play-next',
                            child: Text('下一首播放'),
                          ),
                          const PopupMenuItem(
                            value: 'queue',
                            child: Text('添加到队列'),
                          ),
                          PopupMenuItem(
                            value: 'favorite',
                            child: Text(widget.track.favorite ? '取消收藏' : '收藏'),
                          ),
                          const PopupMenuItem(
                            value: 'playlist',
                            child: Text('添加到歌单'),
                          ),
                          if (!widget.track.remote)
                            const PopupMenuItem(
                              value: 'metadata',
                              child: Text('补充音乐标签'),
                            ),
                          if (widget.track.remote &&
                              widget.track.lastPlayedAt != null)
                            const PopupMenuItem(
                              value: 'history',
                              child: Text('清除播放记录'),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MusicGroupCard extends StatefulWidget {
  const _MusicGroupCard({
    required this.group,
    required this.palette,
    required this.circular,
    required this.onOpen,
    required this.onPlay,
    this.restoreFocus,
    super.key,
  });
  final MusicGroup group;
  final SourceSheetPalette palette;
  final bool circular;
  final VoidCallback onOpen, onPlay;
  final VoidCallback? restoreFocus;

  @override
  State<_MusicGroupCard> createState() => _MusicGroupCardState();
}

class _MusicGroupCardState extends State<_MusicGroupCard> {
  bool _hover = false;
  bool _focused = false;
  final _openFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.restoreFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openFocus.requestFocus();
        widget.restoreFocus?.call();
      });
    }
  }

  @override
  void dispose() {
    _openFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hovered = _hover && !ScrollHoverScope.suppressed(context);
    final showPlay = hovered || _focused;
    var artworkTrack = widget.group.tracks.first;
    for (final track in widget.group.tracks) {
      if ((track.artworkPath?.trim().isNotEmpty ?? false) ||
          (track.remoteArtworkId?.trim().isNotEmpty ?? false)) {
        artworkTrack = track;
        break;
      }
    }
    return Semantics(
      button: true,
      label: '${widget.group.title}，${widget.group.subtitle}',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
          scale: hovered ? 1.012 : 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : DesignTokens.fastMotion,
          child: Focus(
            canRequestFocus: false,
            onFocusChange: (value) => setState(() => _focused = value),
            child: Material(
              color: _focused
                  ? widget.palette.selectedTint.withValues(alpha: .12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                focusNode: _openFocus,
                onTap: widget.onOpen,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MusicTrackArtwork(
                              track: artworkTrack,
                              circular: widget.circular,
                            ),
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: IgnorePointer(
                                ignoring: !showPlay,
                                child: ExcludeFocus(
                                  excluding: !showPlay,
                                  child: AnimatedOpacity(
                                    opacity: showPlay ? 1 : 0,
                                    duration: DesignTokens.fastMotion,
                                    child: IconButton.filled(
                                      tooltip: '播放${widget.group.title}',
                                      onPressed: widget.onPlay,
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                      ),
                                      style: IconButton.styleFrom(
                                        backgroundColor:
                                            widget.palette.selectedTint,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 11),
                      Text(
                        widget.group.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.group.subtitle} · ${widget.group.tracks.length} 首',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.palette.secondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MusicTitleIcon extends StatelessWidget {
  const _MusicTitleIcon({required this.section});
  final MusicLibrarySection section;

  @override
  Widget build(BuildContext context) {
    final colors = switch (section) {
      MusicLibrarySection.songs => const (Color(0xFF2E90FA), Color(0xFF36BFFA)),
      MusicLibrarySection.albums => const (
        Color(0xFFD945F0),
        Color(0xFFA854F7),
      ),
      MusicLibrarySection.artists => const (
        Color(0xFFFA7317),
        Color(0xFFFA913D),
      ),
      MusicLibrarySection.recent => const (
        Color(0xFF3B82F5),
        Color(0xFF6366F2),
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.$1, colors.$2],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: colors.$1.withValues(alpha: .32),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: SizedBox.square(
        dimension: 62,
        child: Icon(
          switch (section) {
            MusicLibrarySection.songs => Icons.music_note_rounded,
            MusicLibrarySection.albums => Icons.album_rounded,
            MusicLibrarySection.artists => Icons.people_alt_rounded,
            MusicLibrarySection.recent => Icons.history_rounded,
          },
          color: Colors.white,
          size: 31,
        ),
      ),
    );
  }
}

String _duration(Duration? value) {
  if (value == null) return '--:--';
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
