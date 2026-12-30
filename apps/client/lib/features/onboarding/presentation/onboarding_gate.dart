import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/onboarding_controller.dart';

class OnboardingGate extends ConsumerWidget {
  const OnboardingGate({
    required this.child,
    required this.onAddSource,
    super.key,
  });

  final Widget child;
  final VoidCallback onAddSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(onboardingProvider);
    final completed = status.asData?.value == true;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(excluding: !completed, child: child),
        if (!completed)
          Positioned.fill(
            // The overlay sits outside the route's Scaffold in MaterialApp.builder.
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.bodyMedium!,
              child: status.hasError
                  ? _OnboardingLoadFailure(
                      onRetry: () => ref.invalidate(onboardingProvider),
                    )
                  : status.asData?.value == false
                  ? OnboardingView(onAddSource: onAddSource)
                  : const _OnboardingLoading(),
            ),
          ),
      ],
    );
  }
}

class OnboardingView extends ConsumerStatefulWidget {
  const OnboardingView({required this.onAddSource, super.key});

  final VoidCallback onAddSource;

  @override
  ConsumerState<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends ConsumerState<OnboardingView> {
  static const _pages = [
    _OnboardingPage(
      icon: Icons.ondemand_video_outlined,
      title: '你好，欢迎使用 ReelNest',
      subtitle: '你的电影、剧集和动漫，从此有一个家。',
      bullets: [
        '媒体资料保存在你的设备和已连接服务器中',
        '本地来源只读取文件，不移动或改写视频',
        '海报墙、播放进度和收藏围绕你的媒体库展开',
      ],
    ),
    _OnboardingPage(
      icon: Icons.add_to_drive_outlined,
      title: '先把收藏接进来',
      subtitle: '本地硬盘、网络位置和媒体服务器都可以。',
      bullets: [
        '本地文件夹、移动硬盘和网络设备可直接扫描',
        '支持连接 Emby、Jellyfin 和 Plex 视频来源',
        '后续新增文件可按你的设置自动增量更新',
      ],
    ),
    _OnboardingPage(
      icon: Icons.auto_awesome_outlined,
      title: '让海报墙完整起来',
      subtitle: '封面、简介、评分和演职人员可以自动补全。',
      bullets: [
        '在设置中配置 TMDB Key 后即可匹配影视资料',
        '本地封面、视频截图和在线元数据均有明确优先级',
        '片库健康中心会提示失效、重复和资料缺口',
      ],
    ),
    _OnboardingPage(
      icon: Icons.play_circle_outline_rounded,
      title: '想怎么看，就怎么看',
      subtitle: '内置播放器为桌面观影提供完整控制。',
      bullets: [
        '字幕、音轨、倍速、画面与快捷键偏好可独立调整',
        '剧集支持续播、下一集和片头片尾标记',
        '远程视频可按来源能力选择画质或离线缓存',
      ],
    ),
    _OnboardingPage(
      icon: Icons.check_circle_outline_rounded,
      title: '可以开始了',
      subtitle: '先添加媒体源，其他选项之后仍可在设置中调整。',
      bullets: [
        '首页会根据你的媒体库生成继续观看和分类内容',
        '保险库用于隔离需要密码保护的私密媒体',
        '所有数据、存储和播放选项都可以随时修改',
      ],
    ),
  ];

  int _step = 0;
  bool _saving = false;
  String? _error;

  bool get _last => _step == _pages.length - 1;

  void _move(int delta) {
    if (_saving) return;
    setState(() {
      _step = (_step + delta).clamp(0, _pages.length - 1);
      _error = null;
    });
  }

  Future<void> _finish({required bool addSource}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(onboardingProvider.notifier).complete();
      if (mounted && addSource) widget.onAddSource();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '首次启动状态保存失败，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final page = _pages[_step];
    return ColoredBox(
      color: palette.page,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
        },
        child: FocusTraversalGroup(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: DecoratedBox(
                    key: const ValueKey('onboarding-surface'),
                    decoration: BoxDecoration(
                      color: palette.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: palette.border),
                      boxShadow: [
                        BoxShadow(
                          color: palette.shadow.withValues(
                            alpha: palette.dark ? .22 : .09,
                          ),
                          blurRadius: 34,
                          offset: const Offset(0, 18),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 28, 28, 22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedSwitcher(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                            child: _OnboardingPageBody(
                              key: ValueKey(_step),
                              page: page,
                              palette: palette,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (
                                var index = 0;
                                index < _pages.length;
                                index++
                              )
                                AnimatedContainer(
                                  key: ValueKey('onboarding-dot-$index'),
                                  duration: reduced
                                      ? Duration.zero
                                      : const Duration(milliseconds: 160),
                                  width: index == _step ? 20 : 7,
                                  height: 7,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: index == _step
                                        ? palette.selectedTint
                                        : palette.secondary.withValues(
                                            alpha: .24,
                                          ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                            ],
                          ),
                          SizedBox(
                            height: 42,
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: reduced
                                    ? Duration.zero
                                    : const Duration(milliseconds: 150),
                                child: _error == null
                                    ? const SizedBox.shrink()
                                    : Text(
                                        _error!,
                                        key: ValueKey(_error),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                          fontSize: 11.5,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final compact = constraints.maxWidth < 430;
                              final leading = SourceSheetButton(
                                key: const ValueKey('onboarding-skip'),
                                label: '跳过',
                                outlined: true,
                                onPressed: _saving
                                    ? null
                                    : () =>
                                          unawaited(_finish(addSource: false)),
                              );
                              final actions = <Widget>[
                                if (_step > 0)
                                  SourceSheetButton(
                                    key: const ValueKey('onboarding-previous'),
                                    label: '上一步',
                                    outlined: true,
                                    onPressed: _saving ? null : () => _move(-1),
                                  ),
                                if (_last) ...[
                                  SourceSheetButton(
                                    key: const ValueKey(
                                      'onboarding-add-source',
                                    ),
                                    label: '现在添加媒体源',
                                    outlined: true,
                                    onPressed: _saving
                                        ? null
                                        : () => unawaited(
                                            _finish(addSource: true),
                                          ),
                                  ),
                                  SourceSheetButton(
                                    key: const ValueKey('onboarding-finish'),
                                    label: _saving ? '正在保存…' : '开始使用',
                                    prominent: true,
                                    onPressed: _saving
                                        ? null
                                        : () => unawaited(
                                            _finish(addSource: false),
                                          ),
                                  ),
                                ] else
                                  SourceSheetButton(
                                    key: const ValueKey('onboarding-next'),
                                    label: '下一步',
                                    prominent: true,
                                    autofocus: true,
                                    onPressed: _saving ? null : () => _move(1),
                                  ),
                              ];
                              if (compact) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      alignment: WrapAlignment.end,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: actions,
                                    ),
                                    const SizedBox(height: 10),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: leading,
                                    ),
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  leading,
                                  const Spacer(),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: actions,
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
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

class _OnboardingPageBody extends StatelessWidget {
  const _OnboardingPageBody({
    required this.page,
    required this.palette,
    super.key,
  });

  final _OnboardingPage page;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 86,
        height: 86,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: palette.prominentGradient,
          borderRadius: BorderRadius.circular(25),
          boxShadow: [
            BoxShadow(
              color: palette.selectedTint.withValues(alpha: .20),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Icon(page.icon, size: 42, color: palette.onAccent),
      ),
      const SizedBox(height: 20),
      Text(
        page.title,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: palette.text,
          fontSize: 25,
          height: 1.15,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        page.subtitle,
        textAlign: TextAlign.center,
        style: TextStyle(color: palette.secondary, fontSize: 13, height: 1.4),
      ),
      const SizedBox(height: 22),
      DecoratedBox(
        decoration: BoxDecoration(
          color: palette.cleanPanelFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              for (var index = 0; index < page.bullets.length; index++) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 17,
                        color: palette.selectedTint,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        page.bullets[index],
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 12.5,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
                if (index < page.bullets.length - 1) const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class _OnboardingLoading extends StatelessWidget {
  const _OnboardingLoading();

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return ColoredBox(
      color: palette.page,
      child: const Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _OnboardingLoadFailure extends StatelessWidget {
  const _OnboardingLoadFailure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return ColoredBox(
      color: palette.page,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 44,
              color: palette.secondary,
            ),
            const SizedBox(height: 12),
            Text('无法读取首次启动状态', style: TextStyle(color: palette.text)),
            const SizedBox(height: 14),
            SourceSheetButton(
              label: '重试',
              prominent: true,
              autofocus: true,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingPage {
  const _OnboardingPage({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.bullets,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> bullets;
}
