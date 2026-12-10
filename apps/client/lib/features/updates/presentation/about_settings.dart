import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../platform/external_links.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_sheet.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/update_provider.dart';

class AboutSettingsPanel extends ConsumerStatefulWidget {
  const AboutSettingsPanel({super.key});

  @override
  ConsumerState<AboutSettingsPanel> createState() => _AboutSettingsPanelState();
}

class _AboutSettingsPanelState extends ConsumerState<AboutSettingsPanel> {
  bool _checking = false;
  bool _restoring = false;
  String? _message;
  bool _error = false;

  Future<void> _check() async {
    if (_checking || _restoring) return;
    setState(() {
      _checking = true;
      _message = null;
      _error = false;
    });
    try {
      final result = await ref.read(appUpdateProvider.notifier).check();
      if (mounted) {
        setState(() {
          _message = switch (result) {
            UpdateCheckResult.available => null,
            UpdateCheckResult.current => '已是最新版本。',
            UpdateCheckResult.unpublished => '项目尚未发布可用版本。',
            UpdateCheckResult.inProgress => '正在检查更新，请稍候。',
          };
        });
      }
    } catch (error) {
      _failed(error, '检查更新失败，请重试。');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _restore() async {
    if (_checking || _restoring) return;
    setState(() {
      _restoring = true;
      _message = null;
      _error = false;
    });
    try {
      await ref.read(appUpdateProvider.notifier).restoreReminder();
      if (mounted) setState(() => _message = '已恢复自动更新提醒。');
    } catch (error) {
      _failed(error, '恢复自动提醒失败，请重试。');
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _failed(Object error, String fallback) {
    if (!mounted) return;
    setState(() {
      _message = error is SourceFailure ? error.message : fallback;
      _error = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(appVersionProvider).asData?.value.display;
    final state = ref.watch(appUpdateProvider).asData?.value;
    final checking = _checking || state?.checking == true;
    return AppSettingsSection(
      title: '关于软件',
      subtitle: '查看 ReelNest 项目和版本更新。',
      icon: Icons.info_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          AppSettingsRow(
            title: 'ReelNest',
            icon: Icons.apps_outlined,
            trailing: SourceSheetButton(
              label: '查看关于…',
              icon: const Icon(Icons.info_outline, size: 16),
              prominent: true,
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const _AboutSheet(),
              ),
            ),
          ),
          AppSettingsRow(
            title: '软件更新',
            icon: Icons.downloading_outlined,
            trailing: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Text(version == null ? '当前版本 —' : '当前版本 $version'),
                SourceSheetButton(
                  key: const ValueKey('app-update-check'),
                  label: checking ? '检查中…' : '检查更新',
                  icon: const Icon(Icons.downloading_outlined, size: 16),
                  onPressed: checking || _restoring ? null : _check,
                ),
              ],
            ),
          ),
          if (state?.skippedTag != null)
            AppSettingsRow(
              title: '更新提醒',
              icon: Icons.notifications_outlined,
              trailing: SourceSheetButton(
                key: const ValueKey('app-update-restore'),
                label: _restoring ? '正在恢复…' : '恢复自动提醒',
                icon: const Icon(Icons.notifications_active_outlined, size: 16),
                onPressed: _restoring || checking ? null : _restore,
              ),
            ),
          AppSettingsFeedbackSlot(message: _message, error: _error),
        ],
      ),
    );
  }
}

class _AboutSheet extends ConsumerWidget {
  const _AboutSheet();

  Future<void> _open(BuildContext context, WidgetRef ref, Uri url) async {
    try {
      await ref.read(externalLinkOpenerProvider)(url);
    } catch (_) {
      if (context.mounted) {
        showAppToast(context, '无法打开浏览器，请重试。', kind: AppFeedbackKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final version = ref.watch(appVersionProvider).asData?.value.display;
    return Dialog(
      backgroundColor: palette.page,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      child: SizedBox(
        width: AppSheetMetrics.compactWidth,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(
                      'assets/branding/reelnest_logo.png',
                      width: 74,
                      height: 74,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          '关于 ReelNest',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (version != null) Text(version),
                        Text(
                          '桌面影音媒体库，整理和播放本地、网络及媒体服务器中的视频和音乐。',
                          style: TextStyle(
                            color: palette.secondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              AppSheetSection(
                title: '项目与反馈',
                icon: const Icon(Icons.link_rounded, size: 17),
                colors: palette.section,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SourceSheetButton(
                      label: 'GitHub 项目',
                      onPressed: () => _open(context, ref, reelNestProjectUrl),
                    ),
                    SourceSheetButton(
                      label: '提交问题',
                      onPressed: () => _open(context, ref, reelNestIssuesUrl),
                    ),
                  ],
                ),
              ),
              AppSheetActionFooter(
                panelBorder: palette.panelBorder,
                solarLightTint: palette.solar,
                actions: [
                  SourceSheetButton(
                    label: '关闭',
                    icon: const Icon(Icons.close_rounded, size: 16),
                    prominent: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
