import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/design_tokens.dart';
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
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_rememberFocusedSetting);
  }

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
    if (_wasTickerEnabled == false && tickerEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = _lastFocusedSetting;
        if (mounted && node != null && node.canRequestFocus) {
          node.requestFocus();
        }
      });
    }
    _wasTickerEnabled = tickerEnabled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberFocusedSetting);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final mode = ref.watch(appearanceProvider);
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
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
                    _section(
                      horizontal,
                      AppSettingsSection(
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
                            onChanged: (value) => ref
                                .read(appearanceProvider.notifier)
                                .setMode(value),
                          ),
                        ),
                      ),
                      top: 0,
                    ),
                    _section(horizontal, const WatchedSettings()),
                    _section(horizontal, const MusicOutputSettingsPanel()),
                    _section(horizontal, const AutomaticScanSettingsPanel()),
                    _section(horizontal, const LocalCoverSettingsPanel()),
                    _section(horizontal, const TmdbSettingsPanel()),
                    _section(horizontal, const TraktSettingsPanel()),
                    _section(
                      horizontal,
                      const AppSettingsSection(
                        title: '账号与同步状态',
                        subtitle: '查看同步冲突和元数据历史。',
                        icon: Icons.sync_rounded,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            TraktConflictsSettingsRow(),
                            MetadataHistorySettings(),
                          ],
                        ),
                      ),
                    ),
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
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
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
            borderRadius: BorderRadius.circular(12),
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
