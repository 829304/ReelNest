import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/home/application/home_source.dart';
import '../features/home/presentation/widgets/home_header.dart';
import '../features/home/presentation/widgets/home_search_results.dart';
import '../features/sources/application/emby_providers.dart';
import '../features/sources/application/source_providers.dart';
import '../ui/theme/app_palette.dart';
import '../ui/theme/design_tokens.dart';

/// Keep search text out of URLs and preserve the navigator below the results.
class DesktopSearchResults extends StatelessWidget {
  const DesktopSearchResults({super.key});
  @override
  Widget build(BuildContext context) {
    final query = context
        .dependOnInheritedWidgetOfExactType<_SearchScope>()!
        .notifier!;
    return ColoredBox(
      color: context.appPalette.page,
      child: CustomScrollView(
        key: ValueKey(query.value),
        slivers: [HomeSearchResults(query: query.value)],
      ),
    );
  }
}

class _SearchScope extends InheritedNotifier<ValueNotifier<String>> {
  const _SearchScope({required super.notifier, required super.child});
}

class DesktopToolbar extends StatefulWidget {
  const DesktopToolbar({
    required this.child,
    required this.toggle,
    required this.searchFocus,
    required this.menu,
    super.key,
  });
  final Widget child, toggle, menu;
  final FocusNode searchFocus;
  @override
  State<DesktopToolbar> createState() => _DesktopToolbarState();
}

class _DesktopToolbarState extends State<DesktopToolbar> {
  final _text = TextEditingController();

  final _query = ValueNotifier('');
  Timer? _debounce;
  final _history = <Uri>[];
  int _index = -1;
  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.of(context);
    if (_router == router) return;
    _router?.routerDelegate.removeListener(_changed);
    _router = router;
    router.routerDelegate.addListener(_changed);
    _record();
  }

  void _changed() {
    _debounce?.cancel();
    setState(_record);
  }

  void _record() {
    final configuration = _router!.routerDelegate.currentConfiguration;
    final last = configuration.lastOrNull;
    final uri = last is ImperativeRouteMatch
        ? last.matches.uri
        : configuration.uri;
    if (_index >= 0 && _history[_index] == uri) return;
    if (_index > 0 && _history[_index - 1] == uri) {
      _index--;
    } else {
      _history.removeRange(_index + 1, _history.length);
      _history.add(uri);
      if (_history.length > 100) _history.removeAt(0);
      _index = _history.length - 1;
    }
    if (uri.path != '/search') {
      widget.searchFocus.unfocus();
      _text.clear();
    } else if (_text.text.isEmpty) {
      _text.text = _query.value;
    }
  }

  void _move(int delta) {
    final router = _router!;
    if (delta < 0 &&
        router.routerDelegate.currentConfiguration.lastOrNull
            is ImperativeRouteMatch &&
        router.canPop()) {
      router.pop();
      return;
    }
    if (_index + delta < 0 || _index + delta >= _history.length) return;
    _index += delta;
    final destination = _history[_index].toString();
    if (destination == '/search') {
      _text.text = _query.value;
      router.push(destination);
    } else {
      _text.clear();
      router.go(destination);
    }
  }

  void _submit() {
    _debounce?.cancel();
    final value = _text.text.trim();
    final searching = _history[_index].path == '/search';
    if (value.isEmpty) {
      if (searching && _index > 0) _move(-1);
      return;
    }
    _query.value = value;
    if (!searching) {
      final focused = widget.searchFocus.hasFocus;
      _router!.push('/search');
      if (focused) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _history[_index].path == '/search') {
            widget.searchFocus.requestFocus();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_changed);
    _debounce?.cancel();
    _text.dispose();
    _query.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uri = _history[_index];
    return CallbackShortcuts(
      bindings: {
        if (_index > 0 && uri.path == '/search')
          const SingleActivator(LogicalKeyboardKey.escape): () => _move(-1),
      },
      child: _SearchScope(
        notifier: _query,
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final scaler = MediaQuery.textScalerOf(context);
                // Keep both groups mounted across the breakpoint so an active
                // composing range and the keyboard focus survive a resize.
                final stacked =
                    box.maxWidth <
                    470 + (scaler.scale(14) - 14).clamp(0, 28) * 9;
                final inset = box.maxWidth < 640
                    ? 6.0
                    : DesignTokens.contentInset(box.maxWidth, normal: 24);
                final width = (box.maxWidth - inset * 2).clamp(
                  0.0,
                  double.infinity,
                );
                final searchWidth = stacked
                    ? width
                    : (width * .49).clamp(210.0, 312.0);
                final fieldHeight = DesignTokens.searchHeight(scaler);
                final rowHeight = fieldHeight.clamp(48.0, double.infinity);
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: inset,
                    vertical: stacked ? 4 : 0,
                  ),
                  child: FocusTraversalGroup(
                    policy: WidgetOrderTraversalPolicy(),
                    child: Flex(
                      direction: stacked ? Axis.vertical : Axis.horizontal,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: stacked ? width : width - searchWidth,
                          height: stacked
                              ? rowHeight
                              : rowHeight.clamp(
                                  DesignTokens.toolbarHeight,
                                  double.infinity,
                                ),
                          child: Row(
                            children: [
                              widget.toggle,
                              IconButton(
                                tooltip: '后退',
                                onPressed: _index > 0 ? () => _move(-1) : null,
                                icon: const Icon(Icons.chevron_left),
                              ),
                              IconButton(
                                tooltip: '前进',
                                onPressed: _index + 1 < _history.length
                                    ? () => _move(1)
                                    : null,
                                icon: const Icon(Icons.chevron_right),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _SourceTitle(uri),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: searchWidth,
                          height: rowHeight,
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Focus(
                                    canRequestFocus: false,
                                    onKeyEvent: (_, event) {
                                      if (event is! KeyDownEvent ||
                                          event.logicalKey !=
                                              LogicalKeyboardKey.escape) {
                                        return KeyEventResult.ignored;
                                      }
                                      if (!_text.value.composing.isCollapsed) {
                                        return KeyEventResult
                                            .skipRemainingHandlers;
                                      }
                                      // Esc can arrive before the debounced route is pushed.
                                      _debounce?.cancel();
                                      _text.clear();
                                      widget.searchFocus.unfocus();
                                      if (uri.path == '/search' && _index > 0) {
                                        _move(-1);
                                      }
                                      return KeyEventResult.handled;
                                    },
                                    child: HomeSearchField(
                                      controller: _text,
                                      focusNode: widget.searchFocus,
                                      onSubmit: _submit,
                                      onChanged: (_) {
                                        _debounce?.cancel();
                                        _debounce = Timer(
                                          const Duration(milliseconds: 180),
                                          _submit,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              widget.menu,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            Expanded(child: widget.child),
          ],
        ),
      ),
    );
  }
}

class _SourceTitle extends ConsumerWidget {
  const _SourceTitle(this.uri);
  final Uri uri;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources =
        ref.watch(sidebarSourcesProvider).value?.where(isHomeSource).toList() ??
        [];
    final current = ref.watch(homeSourcesProvider).value?.firstOrNull;
    if (uri.path == '/' && current != null) {
      return PopupMenuButton<String>(
        key: const ValueKey('home-source-menu'),
        tooltip: '切换首页媒体源',
        position: PopupMenuPosition.under,
        onSelected: ref.read(homeSourceIdProvider.notifier).select,
        itemBuilder: (_) => [
          for (final source in sources)
            CheckedPopupMenuItem<String>(
              key: ValueKey('home-source-${source.id}'),
              value: source.id,
              checked: source.id == current.id,
              child: Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  current.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(Icons.keyboard_arrow_down, size: 18),
            ],
          ),
        ),
      );
    }
    final path = uri.pathSegments;
    final source = path.firstOrNull == 'sources'
        ? sources.where((s) => s.id == path.elementAtOrNull(1)).firstOrNull
        : null;
    final id = uri.queryParameters['library'];
    final library =
        source != null && source.kind.isRemoteVideoSource && id != null
        ? ref
              .watch(embyBrowseCatalogProvider(source.id))
              .value
              ?.where((l) => l.id == id)
              .firstOrNull
              ?.name
        : null;
    final title = source != null
        ? [source.name, ?library].join('  ›  ')
        : switch (uri.path) {
            '/search' => '全局搜索',
            '/sources' => '来源管理',
            '/settings' => '设置',
            '/health/tasks' => '任务中心',
            '/health' => '仪表盘',
            _ => '',
          };
    return Tooltip(
      message: title,
      excludeFromSemantics: true,
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
