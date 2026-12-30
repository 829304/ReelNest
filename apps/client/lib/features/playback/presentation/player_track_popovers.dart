import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../platform/file_picker.dart';
import '../../../player/video_tracks.dart';
import '../../../ui/widgets/slider_overlay_scope.dart';

import '../application/playback_session.dart';
import '../domain/online_subtitle.dart';
import 'player_behavior_settings.dart';
import 'player_episode_rail.dart';
import 'player_basic_settings.dart';
import 'player_precision_controls.dart';
import 'player_visuals.dart';

enum PlayerPanel {
  subtitles,
  audio,
  volume,
  speed,
  episodes,
  settings,
  quality,
  markers,
}

Future<void> showPlayerPanel(
  BuildContext context, {
  required Rect anchor,
  Rect? Function()? measureAnchor,
  required PlayerPanel panel,
  required PlaybackSession session,
  required PlayerPalette palette,
}) {
  var anchorSize = MediaQuery.sizeOf(context);
  var measured = anchor;
  var lastSize = anchorSize;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭播放器面板',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => StatefulBuilder(
      builder: (context, update) {
        final screen = MediaQuery.sizeOf(context);
        // Re-measure after the dock has wrapped, not while its layout is dirty.
        if (measureAnchor != null && screen != lastSize) {
          lastSize = screen;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted ||
                screen != lastSize ||
                ModalRoute.isCurrentOf(context) != true) {
              return;
            }
            final next = measureAnchor();
            if (next != null) {
              update(() {
                measured = next;
                anchorSize = screen;
              });
            }
          });
        }
        final dockInset = anchorSize.height - measured.top + 10;
        final rail = panel == PlayerPanel.episodes;
        final edge = math.min(8.0, screen.shortestSide / 4);
        final preferred = switch (panel) {
          PlayerPanel.subtitles => (394.0, 540.0),
          PlayerPanel.audio => (350.0, 420.0),
          PlayerPanel.volume => (338.0, 420.0),
          PlayerPanel.episodes => (screen.width, screen.height),
          PlayerPanel.speed => (360.0, 420.0),
          PlayerPanel.settings => (420.0, 520.0),
          PlayerPanel.quality => (344.0, 420.0),
          PlayerPanel.markers => (380.0, 480.0),
        };
        final width = math.min(preferred.$1, screen.width - edge * 2);
        // Keep menus attached to the bottom dock when resizing or leaving full screen.
        final center =
            measured.center.dx * screen.width / math.max(1.0, anchorSize.width);
        final left = (center - width / 2)
            .clamp(edge, math.max(edge, screen.width - width - edge))
            .toDouble();
        final bottom = rail
            ? 0.0
            : dockInset
                  .clamp(edge, math.max(edge, screen.height - edge - 128))
                  .toDouble();
        final maxHeight = math.min(preferred.$2, screen.height - bottom - edge);
        return Theme(
          data: playerOverlayThemeData(Theme.of(context)),
          child: Stack(
            children: [
              Positioned(
                right: rail ? 0 : null,
                left: rail ? 0 : left,
                bottom: bottom,
                width: rail ? null : width,
                child: PlayerPanelEntrance(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): () =>
                          Navigator.pop(context),
                    },
                    child: Focus(
                      autofocus: !rail,
                      child: PlayerTrackPopover(
                        panel: panel,
                        session: session,
                        palette: palette,
                        maxHeight: maxHeight,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Anchored controls and the episode rail share the same session.
class PlayerTrackPopover extends StatefulWidget {
  const PlayerTrackPopover({
    required this.panel,
    required this.session,
    required this.palette,
    this.maxHeight = 540,
    super.key,
  });
  final PlayerPanel panel;
  final PlaybackSession session;
  final PlayerPalette palette;
  final double maxHeight;
  @override
  State<PlayerTrackPopover> createState() => _PlayerTrackPopoverState();
}

class _PlayerTrackPopoverState extends State<PlayerTrackPopover> {
  double? _draftVolume;
  String? _filePickerError;
  final _markerPanelUpdates = ValueNotifier<int>(0);
  Object? _onlineSubtitleIdentity;
  bool _didAutoSearchOnlineSubtitles = false;
  PlaybackSession get session => widget.session;
  PlayerPalette get palette => widget.palette;
  @override
  void initState() {
    super.initState();
    _onlineSubtitleIdentity = session.item?.identity;
    session.addListener(_handleSessionChange);
    _refreshServerSubtitles();
    _scheduleOnlineSubtitleSearch();
  }

  @override
  void didUpdateWidget(PlayerTrackPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_handleSessionChange);
      if (oldWidget.panel == PlayerPanel.subtitles) {
        oldWidget.session.cancelOnlineSubtitleSearch();
      }
      session.addListener(_handleSessionChange);
      _onlineSubtitleIdentity = session.item?.identity;
      _didAutoSearchOnlineSubtitles = false;
    } else if (oldWidget.panel == PlayerPanel.subtitles &&
        widget.panel != PlayerPanel.subtitles) {
      session.cancelOnlineSubtitleSearch();
    } else if (oldWidget.panel != PlayerPanel.subtitles &&
        widget.panel == PlayerPanel.subtitles) {
      _didAutoSearchOnlineSubtitles = false;
    }
    if (oldWidget.panel != widget.panel ||
        oldWidget.session != widget.session) {
      _refreshServerSubtitles();
      _scheduleOnlineSubtitleSearch();
    }
  }

  @override
  void dispose() {
    session.removeListener(_handleSessionChange);
    if (widget.panel == PlayerPanel.subtitles) {
      session.cancelOnlineSubtitleSearch();
    }
    _markerPanelUpdates.dispose();
    super.dispose();
  }

  void _handleSessionChange() {
    if (widget.panel != PlayerPanel.subtitles) return;
    final identity = session.item?.identity;
    if (identity != _onlineSubtitleIdentity) {
      _onlineSubtitleIdentity = identity;
      _didAutoSearchOnlineSubtitles = false;
    }
    if (!_didAutoSearchOnlineSubtitles && !session.loading) {
      _scheduleOnlineSubtitleSearch();
    }
  }

  void _scheduleOnlineSubtitleSearch() {
    if (widget.panel != PlayerPanel.subtitles) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.panel != PlayerPanel.subtitles ||
          _didAutoSearchOnlineSubtitles ||
          session.loading ||
          session.item == null) {
        return;
      }
      _didAutoSearchOnlineSubtitles = true;
      _onlineSubtitleIdentity = session.item?.identity;
      unawaited(session.searchOnlineSubtitles());
    });
  }

  void _refreshServerSubtitles() {
    if (widget.panel == PlayerPanel.subtitles && session.item?.remote != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) session.refreshServerSubtitles();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.panel == PlayerPanel.episodes) {
      return Material(
        type: MaterialType.transparency,
        child: PlayerEpisodeRail(session: session, palette: palette),
      );
    }
    return _popover();
  }

  Widget _popover() => AnimatedBuilder(
    animation: widget.panel == PlayerPanel.markers
        ? _markerPanelUpdates
        : Listenable.merge([session, session.tracks, session.volumeLevel]),
    builder: (context, _) => Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: PlayerPanelSurface(
          palette: palette,
          liveMaterial: true,
          shadowRadius: 18,
          shadowOffset: const Offset(0, 8),
          child: SingleChildScrollView(
            padding: widget.panel == PlayerPanel.volume
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 16)
                : const EdgeInsets.all(15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: widget.panel == PlayerPanel.volume ? 14 : 6,
              children: [
                ...switch (widget.panel) {
                  PlayerPanel.audio => _audio(),
                  PlayerPanel.subtitles => _subtitles(),
                  PlayerPanel.volume => _volume(),
                  PlayerPanel.speed => [
                    _header(
                      '播放倍速',
                      session.options.rememberRate && session.item != null
                          ? '记忆本片倍速'
                          : '仅本次播放',
                      '',
                    ),
                    PlayerSpeedControl(session: session, palette: palette),
                  ],
                  PlayerPanel.episodes => const <Widget>[],
                  PlayerPanel.settings => _settings(),
                  PlayerPanel.quality => _quality(),
                  PlayerPanel.markers => [
                    PlayerMarkerPanel(session: session, palette: palette),
                  ],
                },
                if (widget.panel == PlayerPanel.subtitles &&
                    _filePickerError != null)
                  PlayerInlineNotice(
                    key: const ValueKey('subtitle-file-picker-error'),
                    message: _filePickerError!,
                    palette: palette,
                  ),
                if (session.controlError != null)
                  PlayerInlineNotice(
                    message: session.controlError!,
                    palette: palette,
                  ),
                if (session.transitionMessage != null ||
                    session.saveError != null)
                  PlayerInlineNotice(
                    message: session.saveError ?? session.transitionMessage!,
                    palette: palette,
                    kind: session.saveError != null
                        ? PlayerInlineNoticeKind.error
                        : PlayerInlineNoticeKind.information,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  List<Widget> _quality() => [
    _header('清晰度', '根据片源能力切换播放质量', session.quality.label),
    for (final option in session.qualityOptions)
      _row(
        option.id,
        option.label,
        option.detail,
        option.id == session.quality.id,
        () async {
          Navigator.pop(context);
          unawaited(session.selectQuality(option));
        },
      ),
  ];
  List<Widget> _settings() => [
    _header(
      '播放器设置',
      session.options.rememberRate && session.item != null ? '记忆本片倍速' : '仅本次播放',
      '',
    ),
    PlayerSpeedControl(session: session, palette: palette),
    const SizedBox(height: 4),
    _divider(),
    InkWell(
      onTap: () {
        final navigatorContext = Navigator.of(context).context;
        Navigator.pop(context);
        unawaited(
          showPlayerBehaviorSettings(navigatorContext, session, palette),
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          spacing: 10,
          children: [
            Icon(Icons.tune_rounded, size: 19, color: palette.accent),
            Expanded(
              child: Text(
                '打开内置播放器设置',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.primary,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: palette.secondary,
              size: 18,
            ),
          ],
        ),
      ),
    ),
  ];

  Widget _header(String title, String subtitle, String value) =>
      PlayerPanelHeading(
        palette: palette,
        title: title,
        subtitle: subtitle,
        trailing: value.isEmpty
            ? null
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Tooltip(
                  message: value,
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.accent,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
      );

  Widget _row(
    String key,
    String title,
    String? subtitle,
    bool selected,
    Future<void> Function() action, {
    IconData? icon,
  }) => Semantics(
    selected: selected,
    button: true,
    child: PlayerMenuRowSurface(
      key: ValueKey(key),
      palette: palette,
      selected: selected,
      onTap: () => unawaited(action()),
      minHeight: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      fill: Colors.transparent,
      stroke: Colors.transparent,
      child: Row(
        spacing: 12,
        children: [
          if (icon != null)
            Icon(
              icon,
              size: 18,
              color: selected ? palette.accent : palette.secondary,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Tooltip(
                  message: title,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected ? palette.accent : palette.primary,
                    ),
                  ),
                ),
                if (subtitle?.isNotEmpty == true)
                  Tooltip(
                    message: subtitle!,
                    child: Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: palette.secondary),
                    ),
                  ),
              ],
            ),
          ),
          if (selected)
            Icon(Icons.check_circle_rounded, color: palette.accent, size: 19),
        ],
      ),
    ),
  );

  Widget _trackRow(
    VideoTrack track, {
    required String group,
    required int? selectedId,
    required Future<void> Function(int) select,
  }) {
    final name = track.title?.trim() ?? '';
    final language = track.language?.trim().toUpperCase() ?? '';
    final codec = track.codec?.trim().toUpperCase() ?? '';
    final title = name.isNotEmpty
        ? name
        : language.isNotEmpty
        ? language
        : track.displayName;
    final detail = <String>{
      if (group == 'secondary') '显示在画面顶部',
      if (language.isNotEmpty && language != title.toUpperCase()) language,
      if (codec.isNotEmpty && codec != title.toUpperCase()) codec,
      if (track.external) group == 'audio' ? '外部音轨' : '外挂字幕',
      'ID ${track.id}',
    };
    return _row(
      '$group-${track.id}',
      title,
      detail.join(' · '),
      track.id == selectedId,
      () => select(track.id),
      icon: switch (group) {
        'audio' => Icons.graphic_eq_rounded,
        'secondary' => Icons.translate_rounded,
        _ => Icons.subtitles_outlined,
      },
    );
  }

  Widget _divider() => Divider(height: 1, color: palette.divider);
  Widget _section(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: palette.secondary,
      ),
    ),
  );
  List<Widget> _audio() {
    final state = session.tracks.value;
    final selected = state.audio
        .where((t) => t.id == state.audioId)
        .firstOrNull;
    return [
      _header('音轨', '选择声音轨道与语言', selected?.displayName ?? '自动'),
      _row(
        'audio-auto',
        '自动选择',
        '由播放器选择默认音轨',
        selected == null,
        () => session.selectAudio(null),
        icon: Icons.auto_awesome_outlined,
      ),
      if (state.audio.isEmpty)
        Text(
          '播放器暂未回传音轨列表。',
          style: TextStyle(fontSize: 12, color: palette.secondary),
        ),
      for (final track in state.audio)
        _trackRow(
          track,
          group: 'audio',
          selectedId: state.audioId,
          select: session.selectAudio,
        ),
    ];
  }

  List<Widget> _subtitles() {
    final state = session.tracks.value;
    final selected = state.subtitles
        .where((t) => t.id == state.subtitleId)
        .firstOrNull;
    final embedded = state.subtitles.where((t) => !t.external).toList();
    final external = state.subtitles.where((t) => t.external).toList();
    final delay = state.subtitleDelay;
    return [
      _header('字幕', '内嵌、同目录与在线字幕', selected?.displayName ?? '关闭'),
      _row(
        'subtitle-off',
        '关闭字幕',
        null,
        selected == null,
        () => session.selectSubtitle(null),
        icon: Icons.subtitles_off_outlined,
      ),
      _row(
        'subtitle-auto',
        '自动加载目录字幕',
        '扫描同目录字幕文件',
        state.autoSubtitles,
        session.enableAutoSubtitles,
        icon: Icons.folder_open_rounded,
      ),
      _row(
        'subtitle-file',
        '从文件加载…',
        '选择任意位置的字幕文件（srt / ass / vtt 等）',
        false,
        _openSubtitle,
        icon: Icons.note_add_outlined,
      ),
      _divider(),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerSymbolIcon(
                PlayerSymbol.timer,
                size: 12,
                color: palette.secondary,
              ),
              const SizedBox(width: 6),
              Text(
                '字幕快慢',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.secondary,
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                _adjust(
                  '减少',
                  PlayerSymbol.minus,
                  () => session.subtitleDelay(delay - .1),
                ),
                Container(
                  width: 76,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.choiceFill,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${delay.abs() < .001 ? '0.0' : '${delay > 0 ? '+' : ''}${delay.toStringAsFixed(1)}'} 秒',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.primary,
                    ),
                  ),
                ),
                _adjust(
                  '恢复默认',
                  PlayerSymbol.reset,
                  () => session.subtitleDelay(0),
                ),
                _adjust(
                  '增加',
                  PlayerSymbol.plus,
                  () => session.subtitleDelay(delay + .1),
                ),
              ],
            ),
          ),
        ],
      ),
      if (embedded.isNotEmpty) _section('内嵌字幕'),
      for (final track in embedded)
        _trackRow(
          track,
          group: 'subtitle',
          selectedId: state.subtitleId,
          select: session.selectSubtitle,
        ),
      if (session.item?.remote != null) ...[
        _section('服务器字幕'),
        if (session.subtitleError != null) Text(session.subtitleError!),
        for (final stream in session.serverSubtitles)
          _row(
            'server-subtitle-${stream.key}',
            stream.displayName,
            stream.language,
            external.any(
              (t) =>
                  t.externalFilename != null &&
                  session.serverSubtitlePaths[stream.key] != null &&
                  p.equals(
                    t.externalFilename!,
                    session.serverSubtitlePaths[stream.key]!,
                  ) &&
                  t.id == state.subtitleId,
            ),
            () => session.selectServerSubtitle(stream.key),
          ),
        _row(
          'server-subtitle-refresh',
          '刷新服务器字幕',
          null,
          false,
          session.refreshServerSubtitles,
        ),
      ],
      if (session.sidecarSubtitles.isNotEmpty ||
          external.any(
            (t) => !session.serverSubtitlePaths.values.any(
              (path) =>
                  t.externalFilename != null &&
                  p.equals(path, t.externalFilename!),
            ),
          ))
        _section('同目录字幕'),
      for (final file in session.sidecarSubtitles)
        _row(
          'sidecar-${file.path}',
          file.displayName,
          file.languageHint,
          external.any(
            (t) =>
                t.externalFilename != null &&
                p.equals(t.externalFilename!, file.path) &&
                t.id == state.subtitleId,
          ),
          () => session.addSubtitle(file.path),
        ),
      for (final track in external.where(
        (t) =>
            !session.serverSubtitlePaths.values.any(
              (path) =>
                  t.externalFilename != null &&
                  p.equals(path, t.externalFilename!),
            ) &&
            !session.sidecarSubtitles.any(
              (s) =>
                  t.externalFilename != null &&
                  p.equals(s.path, t.externalFilename!),
            ),
      ))
        _trackRow(
          track,
          group: 'subtitle',
          selectedId: state.subtitleId,
          select: session.selectSubtitle,
        ),
      if (state.subtitles.length > 1) ...[
        _section('第二字幕（双语对照）'),
        _row(
          'secondary-off',
          '关闭第二字幕',
          null,
          state.secondarySubtitleId == null,
          () => session.selectSecondarySubtitle(null),
        ),
        for (final track in state.subtitles.where(
          (t) => t.id != state.subtitleId,
        ))
          _trackRow(
            track,
            group: 'secondary',
            selectedId: state.secondarySubtitleId,
            select: session.selectSecondarySubtitle,
          ),
      ],
      ..._onlineSubtitles(),
    ];
  }

  List<Widget> _onlineSubtitles() {
    final results = session.onlineSubtitleResults.take(20).toList();
    final noResults =
        results.isEmpty &&
        session.onlineSubtitleError?.startsWith('未找到字幕') == true;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: _divider(),
      ),
      Row(
        children: [
          Text(
            '在线字幕',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.secondary,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '· Podnapisi${session.hasOpenSubtitlesKey ? ' · OpenSubtitles' : ''}',
              key: const ValueKey('online-subtitle-providers'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: palette.subdued),
            ),
          ),
          const Spacer(),
          if (session.searchingOnlineSubtitles)
            SizedBox(
              key: const ValueKey('online-subtitle-searching'),
              width: 24,
              height: 24,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: CircularProgressIndicator(
                  strokeWidth: 1.7,
                  color: palette.primary,
                ),
              ),
            )
          else
            Tooltip(
              message: '重新搜索',
              child: InkWell(
                key: const ValueKey('online-subtitle-refresh'),
                onTap: () => unawaited(session.searchOnlineSubtitles()),
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    Icons.refresh_rounded,
                    size: 15,
                    color: palette.secondary,
                  ),
                ),
              ),
            ),
        ],
      ),
      if (noResults)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            '暂无在线字幕结果',
            key: const ValueKey('online-subtitle-empty'),
            style: TextStyle(fontSize: 12, color: palette.subdued),
          ),
        )
      else if (session.onlineSubtitleError != null)
        PlayerInlineNotice(
          key: const ValueKey('online-subtitle-error'),
          message: session.onlineSubtitleError!,
          palette: palette,
          kind: results.isEmpty
              ? PlayerInlineNoticeKind.error
              : PlayerInlineNoticeKind.warning,
        )
      else if (!session.searchingOnlineSubtitles && results.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            '暂无在线字幕结果',
            key: const ValueKey('online-subtitle-empty'),
            style: TextStyle(fontSize: 12, color: palette.subdued),
          ),
        ),
      for (final result in results) _onlineSubtitleRow(result),
    ];
  }

  Widget _onlineSubtitleRow(OnlineSubtitleResult result) {
    final downloading = session.downloadingOnlineSubtitleID == result.id;
    final downloaded = session.downloadedOnlineSubtitlePaths.containsKey(
      result.id,
    );
    final downloadBusy = session.downloadingOnlineSubtitleID != null;
    return Semantics(
      button: true,
      selected: downloaded,
      enabled: !downloadBusy,
      label:
          '${result.displayName}，${result.sourceName}，${result.language}，${result.downloads} 次下载',
      child: PlayerMenuRowSurface(
        key: ValueKey('online-subtitle-${result.id}'),
        palette: palette,
        selected: downloaded,
        enabled: !downloadBusy,
        minHeight: 42,
        onTap: () => unawaited(session.downloadOnlineSubtitle(result)),
        child: Row(
          spacing: 9,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: downloading
                  ? Padding(
                      padding: const EdgeInsets.all(2),
                      child: CircularProgressIndicator(
                        strokeWidth: 1.7,
                        color: palette.primary,
                      ),
                    )
                  : Icon(
                      downloaded ? Icons.check_rounded : Icons.download_rounded,
                      size: 15,
                      color: downloaded ? palette.primary : palette.subdued,
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    result.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: downloadBusy && !downloading
                          ? palette.subdued
                          : palette.primary,
                    ),
                  ),
                  Text(
                    '${result.sourceName} · ${result.language} · ${result.downloads} 下载',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: palette.secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _adjust(
    String label,
    PlayerSymbol symbol,
    Future<void> Function() action,
  ) => Tooltip(
    message: label,
    child: InkWell(
      onTap: () => unawaited(action()),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 28,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.choiceFill,
          borderRadius: BorderRadius.circular(8),
        ),
        child: PlayerSymbolIcon(symbol, size: 10.5, color: palette.secondary),
      ),
    ),
  );
  Future<void> _openSubtitle() async {
    if (_filePickerError != null) {
      setState(() => _filePickerError = null);
    }
    try {
      final path = await pickFilePath('字幕文件', const [
        'srt',
        'ass',
        'ssa',
        'sub',
        'vtt',
        'sup',
        'idx',
        'smi',
      ]);
      if (path != null && mounted) await session.addSubtitle(path);
    } catch (_) {
      if (mounted) {
        setState(() => _filePickerError = '无法选择字幕文件，请重试。');
      }
    }
  }

  List<Widget> _volume() {
    final state = session.tracks.value;
    final volume = (_draftVolume ?? session.volumeLevel.value).clamp(
      0.0,
      100.0,
    );
    return [
      _header('音量与输出', '调整响度与播放设备', '${volume.round()}%'),
      Row(
        spacing: 10,
        children: [
          SizedBox(
            width: 22,
            height: 24,
            child: PlayerSymbolIcon(
              volume == 0 ? PlayerSymbol.muted : PlayerSymbol.speaker,
              size: 15,
              color: palette.secondary,
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 26,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 5,
                  activeTrackColor: palette.accent,
                  inactiveTrackColor: palette.trackBase,
                  thumbColor: palette.primary,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: SliderOverlayScope(
                  child: Slider(
                    key: const ValueKey('video-volume'),
                    value: volume,
                    semanticFormatterCallback: (v) => '音量 ${v.round()}%',
                    min: 0,
                    max: 100,
                    onChangeStart: (v) => setState(() => _draftVolume = v),
                    onChanged: (v) {
                      setState(() => _draftVolume = v);
                      unawaited(session.volume(v, remember: false));
                    },
                    onChangeEnd: (v) {
                      setState(() => _draftVolume = null);
                      unawaited(session.volume(v));
                    },
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 26,
            height: 26,
            child: PopupMenuButton<String>(
              tooltip: '输出设备',
              padding: EdgeInsets.zero,
              icon: PlayerSymbolIcon(
                PlayerSymbol.device,
                size: 13,
                color: palette.secondary,
              ),
              initialValue: state.audioDevice,
              onSelected: (name) => unawaited(session.audioDevice(name)),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 'auto',
                  checked: state.audioDevice == 'auto',
                  child: const Text('系统默认'),
                ),
                for (final device in state.devices.where(
                  (d) => d.name != 'auto',
                ))
                  CheckedPopupMenuItem(
                    value: device.name,
                    checked: state.audioDevice == device.name,
                    child: Text(device.displayName),
                  ),
              ],
            ),
          ),
        ],
      ),
      Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '增强',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: palette.secondary,
              ),
            ),
          ),
          for (final boost in [1.0, 1.25, 1.5, 2.0])
            Expanded(
              child: InkWell(
                key: ValueKey('boost-$boost'),
                onTap: () => unawaited(session.volumeBoost(boost)),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: (state.volumeBoost - boost).abs() < .01
                        ? palette.selectedFill
                        : palette.choiceFill,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      boost == 1 ? '关闭' : '${(boost * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: (state.volumeBoost - boost).abs() < .01
                            ? palette.accent
                            : palette.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }
}
