import '../../home/application/home_source.dart';
import '../../health/presentation/space_cleanup_settings.dart';
import 'video_cache_settings.dart';
import 'library_backup_settings.dart';

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/design_tokens.dart';
import '../../../ui/widgets/app_focus_frame.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../health/presentation/ignored_health_settings.dart';
import '../../metadata/presentation/metadata_history_sheet.dart';
import '../../metadata/presentation/tmdb_settings_panel.dart';
import '../../trakt/presentation/trakt_conflicts_sheet.dart';
import '../../trakt/presentation/trakt_settings_panel.dart';
import '../../updates/presentation/about_settings.dart';
import '../../vault/presentation/vault_settings.dart';
import '../application/appearance_controller.dart';
import 'automatic_scan_settings.dart';
import 'local_cover_settings.dart';
import 'music_output_settings_panel.dart';
import 'online_subtitle_settings.dart';
import 'watched_settings.dart';

/// Desktop translation of SettingsView's fixed header and virtualized list.
/// Owning the scroll controller keeps the current section stable across branch
/// switches and modal routes.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with AutomaticKeepAliveClientMixin {
  static const _contentMaxWidth = 860.0;
  static const _headerHeight = 172.0;
  static const _maskHeight = 122.0;
  final ScrollController _scrollController = ScrollController();
  FocusNode? _lastFocusedSetting;
  bool? _wasTickerEnabled;

  @override
  bool get wantKeepAlive => true;

  void _rememberFocusedSetting() {
    final node = FocusManager.instance.primaryFocus;
    final focusContext = node?.context;
    if (!mounted || node == null || focusContext == null) return;
    if (focusContext.findAncestorWidgetOfExactType<SettingsPage>() != null) {
      _lastFocusedSetting = node;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (_wasTickerEnabled != tickerEnabled) {
      if (tickerEnabled) {
        FocusManager.instance.addListener(_rememberFocusedSetting);
      } else {
        FocusManager.instance.removeListener(_rememberFocusedSetting);
      }
    }
    if (_wasTickerEnabled == false && tickerEnabled) {
      _revealTab();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = _lastFocusedSetting;
        if (mounted &&
            node != null &&
            node.context != null &&
            node.canRequestFocus &&
            TickerMode.valuesOf(context).enabled) {
          node.requestFocus();
        }
      });
    }
    _wasTickerEnabled = tickerEnabled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberFocusedSetting);
    for (final node in _tabFocus) {
      node.dispose();
    }
    _scrollController.dispose();
    super.dispose();
  }

  Widget _appearance(ThemeMode mode) => AppSettingsSection(
    key: const ValueKey('settings-section-appearance'),
    title: '外观与布局',
    subtitle: '调整应用的明暗外观。',
    icon: Icons.palette_outlined,
    child: AppSettingsRow(
      title: '界面外观',
      subtitle: '跟随系统或固定使用浅色、深色主题',
      icon: Icons.brightness_6_outlined,
      trailing: _AppearanceSelector(
        value: mode,
        onChanged: (value) =>
            ref.read(appearanceProvider.notifier).setMode(value),
      ),
    ),
  );
  static const _sync = AppSettingsSection(
    title: '账号与同步状态',
    subtitle: '查看同步冲突和元数据历史。',
    icon: Icons.sync_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [TraktConflictsSettingsRow(), MetadataHistorySettings()],
    ),
  );
  static const _groups = [
    ('通用', Icons.tune),
    ('外观', Icons.palette_outlined),
    ('播放', Icons.play_circle_outline),
    ('字幕', Icons.subtitles_outlined),
    ('音频', Icons.graphic_eq),
    ('媒体库', Icons.layers_outlined),
    ('元数据', Icons.description_outlined),
    ('网络与缓存', Icons.cloud_outlined),
    ('隐私与安全', Icons.lock_outline),
    ('备份与恢复', Icons.restore),
    ('关于', Icons.info_outline),
  ];
  int _selected = 1;
  final _visited = {1};
  final _tabFocus = List.generate(
    _groups.length,
    (i) => FocusNode(debugLabel: _groups[i].$1),
  );
  (bool, double, double)? _tabLayout;

  bool _revealScheduled = false;
  void _revealTab() {
    if (_revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      final focused = _tabFocus.where((node) => node.hasFocus).firstOrNull;
      final tab = (focused ?? _tabFocus[_selected]).context;
      if (tab == null) return;
      final scroll = Scrollable.maybeOf(tab);
      final render = tab.findRenderObject();
      if (scroll == null || render == null || !render.attached) return;
      final viewport = scroll.context.findRenderObject();
      if (viewport is RenderBox &&
          render is RenderBox &&
          viewport.hasSize &&
          render.hasSize) {
        final start = render.localToGlobal(Offset.zero, ancestor: viewport);
        final visible = scroll.position.axis == Axis.horizontal
            ? start.dx >= 0 &&
                  start.dx + render.size.width <= viewport.size.width
            : start.dy >= 0 &&
                  start.dy + render.size.height <= viewport.size.height;
        if (visible) return;
      }
      scroll.position.ensureVisible(
        render,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DesignTokens.fastMotion,
      );
    });
  }

  void _select(int i) {
    if (i == _selected) return;
    _lastFocusedSetting = null;
    _tabFocus[i].requestFocus();
    _revealTab();
    setState(() {
      _selected = i;
      _visited.add(i);
    });
  }

  List<Widget> _panels(int i, ThemeMode mode) => switch (i) {
    0 => const [TraktSettingsPanel(), _sync],
    1 => [
      Row(
        children: [
          for (final theme in [ThemeMode.light, ThemeMode.dark])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _ThemePreview(
                  theme,
                  mode == theme,
                  () => ref.read(appearanceProvider.notifier).setMode(theme),
                ),
              ),
            ),
        ],
      ),
      _appearance(mode),
    ],
    2 => const [WatchedSettings(includeStorage: false)],
    3 => const [OnlineSubtitleSettings()],
    4 => const [MusicOutputSettingsPanel()],
    5 => const [
      AutomaticScanSettingsPanel(),
      LocalCoverSettingsPanel(),
      IgnoredHealthSettings(includeStorage: false),
    ],
    6 => const [TmdbSettingsPanel()],
    7 => const [
      AppSettingsSection(
        title: '网络与缓存',
        subtitle: '管理播放缓存和本地存储空间。',
        icon: Icons.cloud_outlined,
        child: Column(children: [VideoCacheSettings(), SpaceCleanupSettings()]),
      ),
    ],
    8 => const [VaultSettings()],
    9 => const [
      AppSettingsSection(
        title: '备份与恢复',
        subtitle: '管理本地媒体库备份。',
        icon: Icons.restore,
        child: LibraryBackupSettings(),
      ),
    ],
    _ => const [AboutSettingsPanel()],
  };

  Widget _desktop(ThemeMode mode) => LayoutBuilder(
    builder: (context, box) {
      final narrow =
          box.maxWidth < 780 || MediaQuery.textScalerOf(context).scale(14) > 19;
      final tabHeight = (MediaQuery.textScalerOf(context).scale(14) * 1.5 + 32)
          .ceilToDouble()
          .clamp(68.0, double.infinity);
      final layout = (narrow, narrow ? box.maxWidth : box.maxHeight, tabHeight);
      if (_tabLayout != layout) {
        _tabLayout = layout;
        _revealTab();
      }
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ((box.maxWidth - (_contentMaxWidth + 178 + 24)) / 2)
              .clamp(box.maxWidth < 500 ? 12.0 : 24.0, double.infinity),
          vertical: box.maxHeight < 500 || box.maxWidth < 500 ? 12 : 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                '设置',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: DesignTokens.headerToControls),
            Expanded(
              child: Flex(
                direction: narrow ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: narrow ? null : 178,
                    height: narrow ? tabHeight : null,
                    child: SingleChildScrollView(
                      primary: false,
                      scrollDirection: narrow ? Axis.horizontal : Axis.vertical,
                      child: Flex(
                        direction: narrow ? Axis.horizontal : Axis.vertical,
                        crossAxisAlignment: narrow
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, g) in _groups.indexed)
                            Padding(
                              padding: const EdgeInsets.all(2),
                              child: Semantics(
                                selected: i == _selected,
                                child: TextButton.icon(
                                  key: ValueKey('settings-tab-${g.$1}'),
                                  focusNode: _tabFocus[i],
                                  onFocusChange: (focused) {
                                    if (focused) _revealTab();
                                  },
                                  style: TextButton.styleFrom(
                                    alignment: Alignment.centerLeft,
                                    minimumSize: const Size(0, 40),
                                    backgroundColor: i == _selected
                                        ? colors.primary.withValues(alpha: .15)
                                        : Colors.transparent,
                                    foregroundColor: i == _selected
                                        ? colors.primary
                                        : colors.onSurface,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        DesignTokens.controlRadius,
                                      ),
                                    ),
                                  ),
                                  onPressed: () => _select(i),
                                  icon: Icon(g.$2, size: 18),
                                  label: Text(g.$1),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24, height: 12),
                  Expanded(
                    child: IndexedStack(
                      index: _selected,
                      children: [
                        for (final (i, g) in _groups.indexed)
                          if (!_visited.contains(i))
                            const SizedBox.shrink()
                          else
                            ExcludeFocus(
                              excluding: i != _selected,
                              child: TickerMode(
                                enabled: i == _selected,
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: _contentMaxWidth,
                                    ),
                                    child: ListView(
                                      primary: false,
                                      key: PageStorageKey('settings-${g.$1}'),
                                      children: [
                                        for (final panel in _panels(i, mode))
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 20,
                                            ),
                                            child: panel,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final mode = ref.watch(appearanceProvider);
    if (usesDesktopShell) return _desktop(mode);
    final palette = SourceSheetPalette.of(context);
    return ColoredBox(
      color: palette.page,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Stack(
          alignment: Alignment.topLeft,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final horizontal = constraints.maxWidth < 500
                    ? 20.0
                    : DesignTokens.pageHorizontal;
                return ListView(
                  key: const PageStorageKey<String>('settings-page-scroll'),
                  controller: _scrollController,
                  padding: EdgeInsets.zero,
                  children: [
                    const SizedBox(height: _headerHeight - 8),
                    _section(horizontal, _appearance(mode), top: 0),
                    _section(horizontal, const WatchedSettings()),
                    _section(horizontal, const MusicOutputSettingsPanel()),
                    _section(horizontal, const AutomaticScanSettingsPanel()),
                    _section(horizontal, const LocalCoverSettingsPanel()),
                    _section(horizontal, const TmdbSettingsPanel()),
                    _section(horizontal, const TraktSettingsPanel()),
                    _section(horizontal, _sync),
                    _section(horizontal, const VaultSettings()),
                    _section(horizontal, const OnlineSubtitleSettings()),
                    _section(horizontal, const IgnoredHealthSettings()),
                    _section(horizontal, const AboutSettingsPanel()),
                    const SizedBox(height: 30),
                  ],
                );
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _maskHeight,
              child: IgnorePointer(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: ColoredBox(
                      color: palette.page.withValues(alpha: .90),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _headerHeight,
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontal = constraints.maxWidth < 500
                        ? 20.0
                        : DesignTokens.pageHorizontal;
                    return Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _contentMaxWidth,
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontal,
                            DesignTokens.pageVertical,
                            horizontal,
                            0,
                          ),
                          child: const AppSettingsHeader(
                            title: '设置',
                            subtitle: '调整播放、媒体库、界面与隐私设置。',
                            icon: Icons.settings_outlined,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(double horizontal, Widget child, {double top = 12}) =>
      Padding(
        padding: EdgeInsets.fromLTRB(horizontal, top, horizontal, 12),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _contentMaxWidth),
            child: child,
          ),
        ),
      );
}

class _AppearanceSelector extends StatelessWidget {
  const _AppearanceSelector({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final labels = {
      ThemeMode.system: '跟随系统',
      ThemeMode.light: '浅色',
      ThemeMode.dark: '深色',
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.4) {
          return AppMenuControl<ThemeMode>(
            key: const ValueKey('settings-appearance-selector'),
            value: value,
            label: labels[value]!,
            values: ThemeMode.values,
            itemLabel: (mode) => labels[mode]!,
            tooltip: '界面外观',
            onSelected: onChanged,
          );
        }
        return Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: palette.control,
            borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
            border: Border.all(color: palette.border),
          ),
          child: SegmentedButton<ThemeMode>(
            key: const ValueKey('settings-appearance-selector'),
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
              ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
              ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
            ],
            selected: {value},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => onChanged(selection.single),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 12),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              side: const WidgetStatePropertyAll(BorderSide.none),
              textStyle: const WidgetStatePropertyAll(
                TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? palette.activePillText
                    : palette.idlePillText,
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? palette.activePill
                    : Colors.transparent,
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview(this.mode, this.selected, this.choose);
  final ThemeMode mode;
  final bool selected;
  final VoidCallback choose;
  @override
  Widget build(BuildContext context) {
    final dark = mode == ThemeMode.dark;
    final colors = Theme.of(context).colorScheme;
    final ink = dark ? Colors.white : Colors.black;
    return AppFocusFrame(
      radius: DesignTokens.cardRadius,
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: dark ? const Color(0xff191510) : const Color(0xfffff9f0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
            side: BorderSide(
              width: DesignTokens.focusWidth,
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: choose,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      for (final c in [Colors.red, Colors.amber, Colors.green])
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: CircleAvatar(radius: 4, backgroundColor: c),
                        ),
                      const Spacer(),
                      Icon(
                        selected ? Icons.check_circle : Icons.circle_outlined,
                        size: 17,
                        color: selected
                            ? colors.primary
                            : ink.withValues(alpha: .3),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final color in [
                        Colors.orange,
                        Colors.teal,
                        Colors.blueGrey,
                      ])
                        Expanded(
                          child: Container(
                            height: 54,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(7),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [color.shade300, color.shade900],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(dark ? '深色模式' : '浅色模式', style: TextStyle(color: ink)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
