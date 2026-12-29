import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../../api/remote_media_models.dart';
import '../../../../domain/media_source.dart';
import '../../../../domain/source_options.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/remote_source_rules.dart';
import '../../application/source_providers.dart';
import '../../data/emby_connection_repository.dart';

Future<bool?> showIosSourceSettingsSheet({
  required BuildContext context,
  required MediaSource source,
  required EmbyConnectionRepository repository,
}) => showCupertinoModalPopup<bool>(
  context: context,
  barrierColor: const Color(0x8C000000),
  builder: (_) =>
      IosSourceSettingsSheet(source: source, repository: repository),
);

Future<MediaSource?> showIosConnectionSheet({
  required BuildContext context,
  required EmbyConnectionRepository repository,
  MediaSource? source,
  MediaSourceKind kind = MediaSourceKind.emby,
}) => showCupertinoModalPopup<MediaSource>(
  context: context,
  barrierColor: const Color(0x8C000000),
  barrierDismissible: false,
  builder: (_) =>
      _IosConnectionSheet(repository: repository, source: source, kind: kind),
);

String _traceTitle(RemoteTraceSyncMode mode) => switch (mode) {
  RemoteTraceSyncMode.bidirectional => '数据双向同步',
  RemoteTraceSyncMode.importOnly => '仅从服务器同步',
  RemoteTraceSyncMode.disabled => '数据不同步',
};

String _traceDetail(RemoteTraceSyncMode mode) => switch (mode) {
  RemoteTraceSyncMode.bidirectional => '播放记录、收藏和已看状态与服务器双向同步。',
  RemoteTraceSyncMode.importOnly => '只读取服务器状态，不向服务器写回。',
  RemoteTraceSyncMode.disabled => '本机痕迹只保存在本机，不写入服务器。',
};

class IosSourceSettingsSheet extends StatefulWidget {
  const IosSourceSettingsSheet({
    required this.source,
    required this.repository,
    super.key,
  });

  final MediaSource source;
  final EmbyConnectionRepository repository;

  @override
  State<IosSourceSettingsSheet> createState() => _IosSourceSettingsSheetState();
}

class _IosSourceSettingsSheetState extends State<IosSourceSettingsSheet> {
  late bool _all;
  late bool _metadata;
  late bool _health;
  late RemoteTraceSyncMode _trace;
  late Set<String> _selected;
  List<EmbyLibrary> _libraries = const [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final options = widget.source.options;
    _selected = options.selectedEmbyLibraryIDs.toSet();
    _all = _selected.isEmpty;
    _metadata = options.includeInMetadataFetch;
    _health = options.includeInHealthCheck;
    _trace = options.remoteTraceSyncMode;
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final libraries = await widget.repository.libraries(widget.source.id);
      if (mounted) {
        setState(() {
          _libraries = selectableIosVideoLibraries(libraries);
        });
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _scopeChanged {
    final previous = widget.source.options.selectedEmbyLibraryIDs.toSet();
    final next = _all ? <String>{} : _selected;
    return previous.length != next.length || !previous.containsAll(next);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.repository.selectLibraries(
        widget.source.id,
        all: _all,
        selected: _selected,
        metadata: _metadata,
        health: _health,
        trace: _trace,
      );
      if (mounted) {
        setState(() => _saving = false);
        Navigator.of(context).pop(_scopeChanged);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = sourceErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return _IosSourceSheetFrame(
      sheetKey: const ValueKey('ios-source-settings-sheet'),
      title: '媒体源设置',
      subtitle: widget.source.name,
      busy: _saving,
      // ignore: sort_child_properties_last
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IosSourceSectionCard(
            title: '同步库',
            subtitle: _all ? '全部媒体库' : '已选 ${_selected.length} 个库',
            icon: CupertinoIcons.rectangle_stack_fill,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _IosLibraryChoiceRow(
                  key: const ValueKey('remote-library-all'),
                  title: '同步全部媒体库',
                  subtitle: '自动纳入服务器新增库',
                  selected: _all,
                  radio: true,
                  enabled: !_saving,
                  onTap: () => setState(() => _all = true),
                ),
                Container(
                  height: .5,
                  margin: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                  color: p.separator.withValues(alpha: .45),
                ),
                _buildLibraryList(p),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _IosSourceSectionCard(
            title: '参与策略',
            subtitle: '元数据、健康检查与同步',
            icon: CupertinoIcons.slider_horizontal_3,
            child: _IosPolicyEditor(
              metadata: _metadata,
              health: _health,
              trace: _trace,
              enabled: !_saving,
              onMetadata: (value) => setState(() => _metadata = value),
              onHealth: (value) => setState(() => _health = value),
              onTrace: (value) => setState(() => _trace = value),
            ),
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 8),
            IosNotice(
              key: const ValueKey('ios-source-settings-error'),
              kind: IosNoticeKind.error,
              message: _saveError!,
            ),
          ],
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: _IosSheetButton(
              key: const ValueKey('ios-source-settings-cancel'),
              label: '取消',
              secondary: true,
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _IosSheetButton(
              key: const ValueKey('ios-source-settings-save'),
              label: _saving
                  ? '保存中'
                  : _scopeChanged
                  ? '保存并同步'
                  : '保存设置',
              onPressed: _saving || (!_all && _selected.isEmpty)
                  ? null
                  : () => unawaited(_save()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryList(IosPalette p) {
    if (_loading) {
      return _IosSourceStateBox(
        key: const ValueKey('remote-libraries-loading'),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CupertinoActivityIndicator(radius: 8, color: p.accent),
            const SizedBox(width: 10),
            Text('正在读取服务器媒体库…', style: IosText.footnote(p)),
          ],
        ),
      );
    }
    if (_loadError case final error?) {
      return _IosSourceStateBox(
        key: const ValueKey('remote-libraries-error'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_triangle,
              size: 24,
              color: p.warning,
            ),
            const SizedBox(height: 8),
            Text(
              '媒体库列表读取失败\n$error',
              textAlign: TextAlign.center,
              style: IosText.footnote(p),
            ),
            const SizedBox(height: 10),
            _IosSmallButton(
              label: '重试',
              onPressed: _saving ? null : () => unawaited(_load()),
            ),
          ],
        ),
      );
    }
    if (_libraries.isEmpty) {
      return _IosSourceStateBox(
        key: const ValueKey('remote-libraries-empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.rectangle_stack,
              size: 28,
              color: p.tertiaryLabel,
            ),
            const SizedBox(height: 8),
            Text('服务器未返回可同步的视频媒体库', style: IosText.callout(p)),
            const SizedBox(height: 4),
            Text(
              '确认账号有权访问电影或剧集媒体库，或稍后重试。',
              textAlign: TextAlign.center,
              style: IosText.footnote(p),
            ),
          ],
        ),
      );
    }
    return Column(
      key: const ValueKey('remote-libraries-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < _libraries.length; index++) ...[
          if (index > 0)
            Container(
              height: .5,
              margin: const EdgeInsets.fromLTRB(6, 2, 6, 2),
              color: p.separator.withValues(alpha: .45),
            ),
          _IosLibraryChoiceRow(
            key: ValueKey('remote-library-${_libraries[index].id}'),
            title: _libraries[index].name,
            subtitle: _libraries[index].typeLabel == _libraries[index].name
                ? ''
                : _libraries[index].typeLabel,
            leadingIcon: _libraryIcon(_libraries[index]),
            selected: !_all && _selected.contains(_libraries[index].id),
            enabled: !_saving,
            onTap: () => setState(() {
              _all = false;
              if (!_selected.add(_libraries[index].id)) {
                _selected.remove(_libraries[index].id);
              }
            }),
          ),
        ],
      ],
    );
  }

  IconData _libraryIcon(EmbyLibrary library) =>
      switch (library.collectionType?.toLowerCase()) {
        'movies' => CupertinoIcons.film,
        'tvshows' => CupertinoIcons.tv,
        'music' => CupertinoIcons.music_note,
        'homevideos' => CupertinoIcons.videocam_fill,
        'livetv' => CupertinoIcons.videocam_fill,
        _ => CupertinoIcons.rectangle_stack,
      };
}

class _IosConnectionSheet extends StatefulWidget {
  const _IosConnectionSheet({
    required this.repository,
    this.source,
    this.kind = MediaSourceKind.emby,
  });

  final EmbyConnectionRepository repository;
  final MediaSource? source;
  final MediaSourceKind kind;

  @override
  State<_IosConnectionSheet> createState() => _IosConnectionSheetState();
}

class _IosConnectionSheetState extends State<_IosConnectionSheet> {
  final _server = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  bool _settings = false;
  bool _metadata = true;
  bool _health = true;
  RemoteTraceSyncMode _trace = RemoteTraceSyncMode.bidirectional;
  String? _error;

  bool get _reauth => widget.source != null;
  MediaSourceKind get _kind => widget.source?.kind ?? widget.kind;
  String get _brand => _kind.label;
  bool get _plex => _kind == MediaSourceKind.plex;
  SourceOptions get _options => remoteSourceOptions(
    includeInMetadataFetch: _metadata,
    includeInHealthCheck: _health,
    remoteTraceSyncMode: _trace,
  );

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      MediaSource? result;
      if (widget.source case final source?) {
        if (_plex) {
          await widget.repository.reauthenticatePlex(source.id, _token.text);
        } else {
          await widget.repository.reauthenticate(
            source.id,
            _username.text,
            _password.text,
          );
        }
        result = source;
      } else {
        result = _plex
            ? await widget.repository.connectPlex(
                _server.text,
                _token.text,
                options: _options,
              )
            : await widget.repository.connect(
                _server.text,
                _username.text,
                _password.text,
                kind: _kind,
                options: _options,
              );
      }
      if (mounted) {
        setState(() => _busy = false);
        Navigator.of(context).pop(result);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = sourceErrorMessage(error);
        });
      }
    }
  }

  void _primaryPressed() {
    if (_busy) return;
    if (!_settings && !_reauth) {
      try {
        validateRemoteConnectionInput(
          kind: _kind,
          server: _server.text,
          username: _username.text,
          token: _token.text,
        );
        setState(() {
          _settings = true;
          _error = null;
        });
      } catch (error) {
        setState(() => _error = sourceErrorMessage(error));
      }
      return;
    }
    unawaited(_submit());
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final subtitle = _settings
        ? '确认扫描、健康检查和同步策略。'
        : _reauth
        ? (_plex ? '填写 Plex Token 以恢复服务器访问。' : '填写服务器地址和登录凭据。')
        : (_plex ? '连接后同步到独立的 Plex 目录。' : '登录后同步到独立的 $_brand 目录。');
    final primaryLabel = _busy
        ? '$_brand 连接中'
        : _settings || _reauth
        ? (_reauth ? (_plex ? '连接' : '登录') : (_plex ? '连接并同步' : '登录并同步'))
        : '下一步';
    return _IosSourceSheetFrame(
      sheetKey: const ValueKey('ios-source-connection-sheet'),
      title: _reauth ? '$_brand 重新认证' : '添加 $_brand',
      subtitle: subtitle,
      busy: _busy,
      // ignore: sort_child_properties_last
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_reauth) ...[
            _IosConnectionSteps(
              key: const ValueKey('remote-source-wizard-steps'),
              current: _settings ? 2 : 1,
            ),
            const SizedBox(height: 8),
          ],
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: !_settings
                ? _IosSourceSectionCard(
                    key: const ValueKey('remote-source-connect-step'),
                    title: '服务器连接',
                    subtitle: _plex ? '填写地址和 Token' : '填写地址和账号',
                    icon: CupertinoIcons.link,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_reauth) ...[
                          _IosSheetTextField(
                            key: ValueKey('${_kind.name}-server'),
                            controller: _server,
                            label: '服务器地址',
                            hint: _plex
                                ? '例如 http://192.168.1.20:32400'
                                : '例如 http://192.168.1.20:8096',
                            enabled: !_busy,
                            keyboardType: TextInputType.url,
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_plex)
                          _IosSheetTextField(
                            key: const ValueKey('plex-token'),
                            controller: _token,
                            label: 'Plex Token',
                            hint: 'Plex Token',
                            enabled: !_busy,
                            password: true,
                          )
                        else ...[
                          _IosSheetTextField(
                            key: ValueKey('${_kind.name}-username'),
                            controller: _username,
                            label: '用户名',
                            hint: '用户名',
                            enabled: !_busy,
                          ),
                          const SizedBox(height: 8),
                          _IosSheetTextField(
                            key: ValueKey('${_kind.name}-password'),
                            controller: _password,
                            label: '密码',
                            hint: '密码',
                            enabled: !_busy,
                            password: true,
                          ),
                        ],
                      ],
                    ),
                  )
                : _IosSourceSectionCard(
                    key: const ValueKey('remote-source-settings-step'),
                    title: '参与策略',
                    subtitle: '元数据、健康检查与同步',
                    icon: CupertinoIcons.slider_horizontal_3,
                    child: _IosPolicyEditor(
                      metadata: _metadata,
                      health: _health,
                      trace: _trace,
                      enabled: !_busy,
                      onMetadata: (value) => setState(() => _metadata = value),
                      onHealth: (value) => setState(() => _health = value),
                      onTrace: (value) => setState(() => _trace = value),
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            _plex ? 'Plex Token 仅保存在本机安全存储中。' : '凭据仅保存在本机安全存储中。',
            style: IosText.caption(p).copyWith(fontSize: 11.5),
          ),
          if (_busy) ...[
            const SizedBox(height: 8),
            IosNotice(
              key: const ValueKey('ios-source-connection-busy'),
              kind: IosNoticeKind.info,
              message: '正在连接 $_brand，请稍候…',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            IosNotice(
              key: const ValueKey('ios-source-connection-error'),
              kind: IosNoticeKind.error,
              message: _error!,
            ),
          ],
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: _IosSheetButton(
              key: const ValueKey('ios-source-connection-secondary'),
              label: _settings ? '上一步' : '取消',
              secondary: true,
              onPressed: _busy
                  ? null
                  : () {
                      if (_settings) {
                        setState(() => _settings = false);
                      } else {
                        Navigator.of(context).pop();
                      }
                    },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _IosSheetButton(
              key: const ValueKey('ios-source-connection-primary'),
              label: primaryLabel,
              onPressed: _busy ? null : _primaryPressed,
            ),
          ),
        ],
      ),
    );
  }
}

class _IosSourceSheetFrame extends StatelessWidget {
  const _IosSourceSheetFrame({
    required this.sheetKey,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.footer,
    this.busy = false,
  });

  final Key sheetKey;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget footer;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final media = MediaQuery.of(context);
    final insets = media.viewInsets.bottom;
    final maxHeight = math.min(
      media.size.height * .92,
      math.max(300.0, media.size.height - media.padding.top - insets - 24),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: insets),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Container(
            key: sheetKey,
            width: double.infinity,
            decoration: BoxDecoration(
              color: p.background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              border: Border(
                top: BorderSide(
                  color: p.separator.withValues(alpha: .55),
                  width: .5,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: p.shadow.withValues(alpha: .22),
                  blurRadius: 22,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  Center(
                    child: Container(
                      width: 34,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.tertiaryLabel.withValues(alpha: .5),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: IosText.headline(p)
                                      .copyWith(fontSize: 17, height: 1.2),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(subtitle, style: IosText.footnote(p)),
                            ],
                          ),
                        ),
                        if (busy)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, right: 4),
                            child: CupertinoActivityIndicator(
                              radius: 8,
                              color: p.accent,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                      child: child,
                    ),
                  ),
                  Container(
                    height: .5,
                    color: p.separator.withValues(alpha: .55),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: footer,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IosSourceSectionCard extends StatelessWidget {
  const _IosSourceSectionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: p.separator.withValues(alpha: .55),
          width: .5,
        ),
      ),
      // ignore: sort_child_properties_last
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 14, color: p.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: IosText.callout(p).copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle case final subtitle?) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption(p).copyWith(fontSize: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _IosLibraryChoiceRow extends StatelessWidget {
  const _IosLibraryChoiceRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.leadingIcon,
    this.radio = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final IconData? leadingIcon;
  final bool radio;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: title,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : const Color(0x00000000),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              _IosSelectionIndicator(
                selected: selected,
                radio: radio,
                enabled: enabled,
              ),
              if (leadingIcon != null) ...[
                const SizedBox(width: 8),
                Icon(
                  leadingIcon,
                  size: 17,
                  color: selected
                      ? p.accent
                      : p.secondaryLabel.withValues(alpha: .9),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          IosText.callout(
                            p,
                            color: enabled ? p.label : p.tertiaryLabel,
                          ).copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption(p).copyWith(fontSize: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSelectionIndicator extends StatelessWidget {
  const _IosSelectionIndicator({
    required this.selected,
    required this.radio,
    required this.enabled,
  });

  final bool selected;
  final bool radio;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: selected
            ? p.accent
            : enabled
            ? p.card
            : p.fill,
        shape: radio ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: radio ? null : BorderRadius.circular(5),
        border: Border.all(
          color: selected
              ? p.accent
              : p.tertiaryLabel.withValues(alpha: enabled ? .8 : .4),
          width: 1.5,
        ),
      ),
      child: selected
          ? Icon(CupertinoIcons.checkmark, size: 12, color: p.onAccent)
          : null,
    );
  }
}

class _IosPolicyEditor extends StatelessWidget {
  const _IosPolicyEditor({
    required this.metadata,
    required this.health,
    required this.trace,
    required this.enabled,
    required this.onMetadata,
    required this.onHealth,
    required this.onTrace,
  });

  final bool metadata;
  final bool health;
  final bool enabled;
  final RemoteTraceSyncMode trace;
  final ValueChanged<bool> onMetadata;
  final ValueChanged<bool> onHealth;
  final ValueChanged<RemoteTraceSyncMode> onTrace;

  Future<void> _pickTrace(BuildContext context) async {
    final chosen = await showCupertinoModalPopup<RemoteTraceSyncMode>(
      context: context,
      barrierColor: const Color(0x8C000000),
      builder: (_) => _IosTracePickerSheet(current: trace),
    );
    if (chosen != null) onTrace(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    Widget divider() => Container(
      height: .5,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: p.separator.withValues(alpha: .5),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _IosPolicySwitchRow(
          key: const ValueKey('remote-policy-metadata'),
          title: '参与元数据拉取',
          value: metadata,
          enabled: enabled,
          onChanged: onMetadata,
        ),
        divider(),
        _IosPolicySwitchRow(
          key: const ValueKey('remote-policy-health'),
          title: '参与健康检查',
          value: health,
          enabled: enabled,
          onChanged: onHealth,
        ),
        divider(),
        Semantics(
          button: true,
          label: '痕迹数据同步，${_traceTitle(trace)}',
          child: GestureDetector(
            key: const ValueKey('remote-trace-sync-menu'),
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => unawaited(_pickTrace(context)) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '痕迹数据同步',
                      style: IosText.callout(
                        p,
                      ).copyWith(fontSize: 14.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _traceTitle(trace),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.caption(
                        p,
                        color: p.accent,
                      ).copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 1),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 12,
                    color: p.tertiaryLabel,
                  ),
                ],
              ),
            ),
          ),
        ),
        Text(
          _traceDetail(trace),
          style: IosText.caption(p).copyWith(fontSize: 11.5, height: 1.3),
        ),
      ],
    );
  }
}

class _IosPolicySwitchRow extends StatelessWidget {
  const _IosPolicySwitchRow({
    required this.title,
    required this.value,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: IosText.callout(p)
                  .copyWith(fontSize: 14.5, fontWeight: FontWeight.w500),
            ),
          ),
          Transform.scale(
            scale: .86,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: p.accent,
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _IosTracePickerSheet extends StatelessWidget {
  const _IosTracePickerSheet({required this.current});

  final RemoteTraceSyncMode current;

  @override
  Widget build(BuildContext context) {
    return IosBottomSheetPanel(
      title: '痕迹数据同步',
      subtitle: '本机记录与服务器的同步方式',
      maxHeightFactor: .72,
      // ignore: sort_child_properties_last
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final mode in RemoteTraceSyncMode.values)
            _IosTraceOptionRow(
              key: ValueKey('remote-trace-sync-${mode.name}'),
              title: _traceTitle(mode),
              subtitle: _traceDetail(mode),
              selected: mode == current,
              onTap: () => Navigator.of(context).pop(mode),
            ),
        ],
      ),
    );
  }
}

class _IosTraceOptionRow extends StatelessWidget {
  const _IosTraceOptionRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : p.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: .45)
                  : p.separator.withValues(alpha: .55),
              width: selected ? .8 : .5,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IosSelectionIndicator(
                selected: selected,
                radio: true,
                enabled: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          IosText.callout(
                            p,
                            color: selected ? p.accent : p.label,
                          ).copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: IosText.caption(p)
                          .copyWith(fontSize: 11.5, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosConnectionSteps extends StatelessWidget {
  const _IosConnectionSteps({required this.current, super.key});

  final int current;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    Widget step(int index, String label) {
      final active = current == index;
      final done = current > index;
      return Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active || done ? p.accent : p.fill,
                shape: BoxShape.circle,
              ),
              child: done
                  ? Icon(CupertinoIcons.checkmark, size: 11, color: p.onAccent)
                  : Text(
                      '$index',
                      style: IosText.caption(p).copyWith(
                        fontSize: 10.5,
                        color: active ? p.onAccent : p.secondaryLabel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style:
                  IosText.caption(
                    p,
                    color: active ? p.label : p.secondaryLabel,
                  ).copyWith(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          step(1, '连接'),
          Container(
            width: 24,
            height: .5,
            color: p.separator.withValues(alpha: .7),
          ),
          step(2, '策略'),
        ],
      ),
    );
  }
}

class _IosSheetTextField extends StatelessWidget {
  const _IosSheetTextField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.enabled,
    this.password = false,
    this.keyboardType,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final bool enabled;
  final bool password;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: IosText.caption(p)
              .copyWith(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        CupertinoTextField(
          controller: controller,
          enabled: enabled,
          obscureText: password,
          autocorrect: false,
          enableSuggestions: !password,
          keyboardType: keyboardType,
          style: IosText.callout(p).copyWith(fontSize: 14.5),
          placeholder: hint,
          placeholderStyle: IosText.callout(
            p,
            color: p.tertiaryLabel,
          ).copyWith(fontSize: 14),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: p.separator.withValues(alpha: .65),
              width: .5,
            ),
          ),
        ),
      ],
    );
  }
}

class _IosSourceStateBox extends StatelessWidget {
  const _IosSourceStateBox({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 88),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: p.separator.withValues(alpha: .55),
          width: .5,
        ),
      ),
      child: child,
    );
  }
}

class _IosSheetButton extends StatelessWidget {
  const _IosSheetButton({
    required this.label,
    required this.onPressed,
    this.secondary = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: secondary ? p.fill : p.accent,
      disabledColor: (secondary ? p.fill : p.accent).withValues(alpha: .4),
      borderRadius: BorderRadius.circular(11),
      onPressed: onPressed,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: IosText.button(p)
            .copyWith(fontSize: 14.5, color: secondary ? p.label : p.onAccent),
      ),
    );
  }
}

class _IosSmallButton extends StatelessWidget {
  const _IosSmallButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      minimumSize: const Size(44, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: p.fill,
      borderRadius: BorderRadius.circular(10),
      onPressed: onPressed,
      child: Text(
        label,
        style: IosText.footnote(p).copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
