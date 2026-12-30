import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../application/playback_session.dart';
import 'player_basic_settings.dart';
import 'player_gesture_settings.dart';
import 'player_shortcut_settings.dart';
import 'player_subtitle_sync_settings.dart';
import 'player_video_display_settings.dart';
import 'player_visuals.dart';

enum PlayerAdvancedSettingsTab {
  playback,
  sync,
  video,
  subtitles,
  shortcuts,
  gestures,
}

extension on PlayerAdvancedSettingsTab {
  String get title => switch (this) {
    PlayerAdvancedSettingsTab.playback => '播放',
    PlayerAdvancedSettingsTab.sync => '音画同步',
    PlayerAdvancedSettingsTab.video => '画面',
    PlayerAdvancedSettingsTab.subtitles => '字幕',
    PlayerAdvancedSettingsTab.shortcuts => '快捷键',
    PlayerAdvancedSettingsTab.gestures => '触控板',
  };

  IconData get icon => switch (this) {
    PlayerAdvancedSettingsTab.playback => Icons.play_circle_outline_rounded,
    PlayerAdvancedSettingsTab.sync => Icons.graphic_eq_rounded,
    PlayerAdvancedSettingsTab.video => Icons.aspect_ratio_rounded,
    PlayerAdvancedSettingsTab.subtitles => Icons.closed_caption_outlined,
    PlayerAdvancedSettingsTab.shortcuts => Icons.keyboard_rounded,
    PlayerAdvancedSettingsTab.gestures => Icons.gesture_rounded,
  };
}

/// PlayerAdvancedSettingsOverlay's frame and currently migrated settings tabs.
Future<void> showPlayerBehaviorSettings(
  BuildContext context,
  PlaybackSession session,
  PlayerPalette palette,
) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: '关闭播放器更多设置',
  barrierColor: Colors.black.withValues(alpha: .26),
  transitionDuration: Duration.zero,
  pageBuilder: (context, _, _) => Theme(
    data: playerOverlayThemeData(Theme.of(context)),
    child: _PlayerBehaviorSettingsDialog(session: session, palette: palette),
  ),
);

class _PlayerBehaviorSettingsDialog extends StatefulWidget {
  const _PlayerBehaviorSettingsDialog({
    required this.session,
    required this.palette,
  });

  final PlaybackSession session;
  final PlayerPalette palette;

  @override
  State<_PlayerBehaviorSettingsDialog> createState() =>
      _PlayerBehaviorSettingsDialogState();
}

class _PlayerBehaviorSettingsDialogState
    extends State<_PlayerBehaviorSettingsDialog> {
  PlayerAdvancedSettingsTab selected = PlayerAdvancedSettingsTab.playback;
  Future<List<String>>? fontFamilies;
  int shortcutEditorEpoch = 0;

  PlaybackSession get session => widget.session;
  PlayerPalette get palette => widget.palette;

  void select(PlayerAdvancedSettingsTab tab) {
    if (selected == tab) return;
    setState(() {
      if (selected == PlayerAdvancedSettingsTab.shortcuts) {
        // A later same-frame selection must still create a fresh recorder.
        // Otherwise a recorded key could survive a rapid/programmatic tab
        // round-trip even though the editor was left in between.
        shortcutEditorEpoch++;
      }
      selected = tab;
      if (tab == PlayerAdvancedSettingsTab.subtitles) {
        fontFamilies ??= session.subtitleFontFamilies;
      }
    });
  }

  void retryFonts() => setState(() {
    fontFamilies = session.subtitleFontFamilies;
  });

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final horizontalInset = screen.width < 760 ? 12.0 : 46.0;
    final verticalInset = screen.height < 560 ? 12.0 : 46.0;
    final dialogWidth = (screen.width - horizontalInset * 2)
        .clamp(0, 900)
        .toDouble();
    final dialogHeight = (screen.height - verticalInset * 2)
        .clamp(0, 660)
        .toDouble();
    final compact = dialogWidth < 720;
    final narrow = dialogWidth < 610;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: PlayerPanelEntrance(
            child: Material(
              type: MaterialType.transparency,
              child: SizedBox(
                key: const ValueKey('player-settings-dialog'),
                width: dialogWidth,
                height: dialogHeight,
                child: PlayerPanelSurface(
                  palette: palette,
                  radius: 24,
                  shadowRadius: 22,
                  shadowOffset: const Offset(0, 10),
                  child: Column(
                    children: [
                      _header(context),
                      _controlNotice(),
                      if (narrow) _navigation(true),
                      Divider(height: 1, color: palette.rowStroke),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!narrow) ...[
                              SizedBox(
                                width: compact ? 146 : 172,
                                child: _navigation(false),
                              ),
                              VerticalDivider(width: 1, color: palette.divider),
                            ],
                            Expanded(
                              child:
                                  selected ==
                                      PlayerAdvancedSettingsTab.shortcuts
                                  ? PlayerShortcutSettings(
                                      key: ValueKey(
                                        'player-shortcut-settings-$shortcutEditorEpoch',
                                      ),
                                      session: session,
                                      palette: palette,
                                    )
                                  : SingleChildScrollView(
                                      key: ValueKey(
                                        'player-settings-content-${selected.name}',
                                      ),
                                      padding: EdgeInsets.fromLTRB(
                                        compact ? 14 : 18,
                                        16,
                                        compact ? 14 : 18,
                                        18,
                                      ),
                                      child: switch (selected) {
                                        PlayerAdvancedSettingsTab.playback =>
                                          PlayerBasicSettings(
                                            session: session,
                                            palette: palette,
                                            showControlError: false,
                                          ),
                                        PlayerAdvancedSettingsTab.sync =>
                                          PlayerSyncSettings(
                                            session: session,
                                            palette: palette,
                                            showControlError: false,
                                          ),
                                        PlayerAdvancedSettingsTab.video =>
                                          PlayerVideoDisplaySettings(
                                            session: session,
                                            palette: palette,
                                            showControlError: false,
                                          ),
                                        PlayerAdvancedSettingsTab.subtitles =>
                                          PlayerSubtitleStyleSettings(
                                            session: session,
                                            palette: palette,
                                            fontFamilies: fontFamilies ??=
                                                session.subtitleFontFamilies,
                                            onRetryFonts: retryFonts,
                                            showControlError: false,
                                          ),
                                        PlayerAdvancedSettingsTab.shortcuts =>
                                          const SizedBox.shrink(),
                                        PlayerAdvancedSettingsTab.gestures =>
                                          PlayerGestureSettings(
                                            session: session,
                                            palette: palette,
                                          ),
                                      },
                                    ),
                            ),
                          ],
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

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 15, 14, 9),
    child: PlayerPanelHeading(
      palette: palette,
      title: '播放器更多设置',
      trailing: PlayerPanelClose(
        palette: palette,
        tooltip: '关闭设置',
        onPressed: () => Navigator.pop(context),
      ),
    ),
  );

  Widget _controlNotice() => AnimatedBuilder(
    animation: session,
    builder: (context, _) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 100),
      child: session.controlError == null
          ? const SizedBox.shrink(
              key: ValueKey('player-settings-control-error-empty'),
            )
          : Padding(
              key: const ValueKey('player-settings-control-error'),
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: PlayerInlineNotice(
                message: session.controlError!,
                palette: palette,
              ),
            ),
    ),
  );

  Widget _navigation(bool horizontal) {
    final items = [
      for (final tab in PlayerAdvancedSettingsTab.values)
        Semantics(
          button: true,
          selected: selected == tab,
          child: PlayerMenuRowSurface(
            key: ValueKey('player-settings-tab-${tab.name}'),
            palette: palette,
            onTap: () => select(tab),
            selected: selected == tab,
            fill: Colors.transparent,
            stroke: Colors.transparent,
            minHeight: 40,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              mainAxisSize: horizontal ? MainAxisSize.min : MainAxisSize.max,
              spacing: 10,
              children: [
                Icon(
                  tab.icon,
                  size: 17,
                  color: selected == tab ? palette.accent : palette.secondary,
                ),
                Flexible(
                  child: Text(
                    tab.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected == tab ? palette.accent : palette.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
    return ColoredBox(
      color: palette.rowFill,
      child: SingleChildScrollView(
        scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: horizontal ? 6 : 14,
        ),
        child: horizontal
            ? Row(spacing: 4, children: items)
            : Column(spacing: 5, children: items),
      ),
    );
  }
}
