import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../platform/external_links.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_sheet.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/update_provider.dart';

/// The root navigator also presents updates discovered outside Settings.
class AppUpdatePresenter extends ConsumerStatefulWidget {
  const AppUpdatePresenter({
    required this.navigatorKey,
    required this.child,
    this.checkOnStartup = false,
    this.readyToPresent = true,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final bool checkOnStartup;
  final bool readyToPresent;

  @override
  ConsumerState<AppUpdatePresenter> createState() => _AppUpdatePresenterState();
}

class _AppUpdatePresenterState extends ConsumerState<AppUpdatePresenter> {
  bool _promptScheduled = false;
  bool _presenting = false;

  @override
  void initState() {
    super.initState();
    if (widget.checkOnStartup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_checkAutomatically());
      });
    }
  }

  Future<void> _checkAutomatically() async {
    try {
      await ref.read(appUpdateProvider.notifier).check(manual: false);
    } catch (_) {
      // Automatic checks stay silent, including network failures.
    }
  }

  Future<void> _present() async {
    if (!mounted || _presenting || !widget.readyToPresent) return;
    final release = ref.read(appUpdateProvider).asData?.value.release;
    final navigator = widget.navigatorKey.currentState;
    if (release == null || navigator == null || !navigator.mounted) return;

    _presenting = true;
    try {
      await navigator.push<void>(
        DialogRoute<void>(
          context: navigator.context,
          builder: (_) => _AppUpdateSheet(release: release),
        ),
      );
    } finally {
      if (mounted) {
        ref.read(appUpdateProvider.notifier).dismiss(release.tag);
        setState(() => _presenting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final release = ref.watch(
      appUpdateProvider.select((value) => value.asData?.value.release),
    );
    if (release != null &&
        widget.readyToPresent &&
        !_presenting &&
        !_promptScheduled) {
      _promptScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _promptScheduled = false;
        unawaited(_present());
      });
    }
    return widget.child;
  }
}

class _AppUpdateSheet extends ConsumerStatefulWidget {
  const _AppUpdateSheet({required this.release});

  final AppRelease release;

  @override
  ConsumerState<_AppUpdateSheet> createState() => _AppUpdateSheetState();
}

class _AppUpdateSheetState extends ConsumerState<_AppUpdateSheet> {
  late final _notes = _parseNotes(widget.release.notes);
  bool _busy = false;
  String? _error;

  Future<void> _act(Future<void> Function() action, String fallback) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is SourceFailure ? error.message : fallback;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final asset = release.download;
    final version = ref.watch(appVersionProvider).asData?.value.display ?? '—';
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final localizations = MaterialLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        key: const ValueKey('app-update-prompt'),
        backgroundColor: palette.page,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.border),
        ),
        child: SizedBox(
          width: 600,
          height: 660,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            AppSheetHeader(
                              title: '发现新版本',
                              subtitle: [
                                'ReelNest ${release.version}',
                                if (release.title.trim().isNotEmpty)
                                  release.title,
                              ].join(' · '),
                              icon: Icon(
                                Icons.auto_awesome_outlined,
                                size: 28,
                                color: palette.selectedTint,
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _UpdateMeta(
                                  '当前版本',
                                  version,
                                  Icons.desktop_windows_outlined,
                                ),
                                _UpdateMeta(
                                  '最新版本',
                                  release.version,
                                  Icons.new_releases_outlined,
                                ),
                                if (release.publishedAt case final date?)
                                  _UpdateMeta(
                                    '发布日期',
                                    localizations.formatMediumDate(
                                      date.toLocal(),
                                    ),
                                    Icons.calendar_today_outlined,
                                  ),
                                if (asset != null)
                                  _UpdateMeta(
                                    '安装包',
                                    asset.size > 0
                                        ? '${asset.name} · ${_size(asset.size)}'
                                        : asset.name,
                                    Icons.inventory_2_outlined,
                                  ),
                              ],
                            ),
                            if (_notes.isEmpty)
                              AppInfoNote(
                                text: '此版本未提供更新日志，可前往 Release 页面查看详情。',
                                icon: const Icon(
                                  Icons.description_outlined,
                                  size: 14,
                                ),
                                surface: palette.card,
                                border: palette.border,
                                iconTint: palette.selectedTint,
                                textColor: palette.secondary,
                              )
                            else
                              const Text(
                                '更新内容',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            const SizedBox(height: 2),
                          ],
                        ),
                      ),
                      SliverList.builder(
                        itemCount: _notes.length,
                        itemBuilder: (context, index) {
                          final (title, items) = _notes[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: palette.card,
                              border: Border.all(color: palette.border),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                if (title != '更新内容')
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                for (final item in items)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '•',
                                        style: TextStyle(
                                          color: palette.selectedTint,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: SelectableText(item)),
                                    ],
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 8),
                  AppInlineNotice(message: error, kind: AppFeedbackKind.error),
                ],
                const SizedBox(height: 10),
                AppSheetActionFooter(
                  panelBorder: palette.panelBorder,
                  solarLightTint: palette.solar,
                  actions: [
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          SourceSheetButton(
                            label: '跳过此版',
                            onPressed: _busy
                                ? null
                                : () => _act(
                                    () => ref
                                        .read(appUpdateProvider.notifier)
                                        .skip(release.tag),
                                    '保存跳过记录失败，请重试。',
                                  ),
                          ),
                          SourceSheetButton(
                            label: asset == null ? '打开 Release' : '下载更新',
                            icon: Icon(
                              asset == null
                                  ? Icons.open_in_new_rounded
                                  : Icons.download_rounded,
                              size: 16,
                            ),
                            prominent: true,
                            autofocus: true,
                            onPressed: _busy
                                ? null
                                : () => _act(
                                    () => ref.read(externalLinkOpenerProvider)(
                                      asset?.url ?? release.pageUrl,
                                    ),
                                    '无法打开浏览器，请重试。',
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UpdateMeta extends StatelessWidget {
  const _UpdateMeta(this.title, this.value, this.icon);

  final String title, value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return Tooltip(
      message: value,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 260),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: palette.card,
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: palette.selectedTint),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: palette.secondary, fontSize: 11),
                  ),
                  Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _size(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = bytes.toDouble();
  var unit = 0;
  while (size >= 1000 && unit < units.length - 1) {
    size /= 1000;
    unit++;
  }
  return '${size.toStringAsFixed(unit == 0 || size == size.roundToDouble() ? 0 : 1)} ${units[unit]}';
}

List<(String, List<String>)> _parseNotes(String notes) {
  const defaultTitle = '更新内容';
  final sections = <(String, List<String>)>[];
  final marker = RegExp(r'^(?:[-*+]|\d+\.)\s+');
  final heading = RegExp(r'^#+\s*|\s*#+$');
  var title = defaultTitle;
  var lines = <String>[];
  for (final raw in notes.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (lines.isNotEmpty) sections.add((title, lines));
      title = line.replaceAll(heading, '').trim();
      if (title.isEmpty) title = defaultTitle;
      lines = [];
    } else {
      final item = line.replaceFirst(marker, '').trim();
      if (item.isNotEmpty) lines.add(item);
    }
  }
  if (lines.isNotEmpty) sections.add((title, lines));
  return sections;
}
