import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../platform/external_links.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_policy_switch.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/trakt_providers.dart';

enum _Work { configure, connect, disconnect, setEnabled, importState }

class TraktSettingsPanel extends ConsumerStatefulWidget {
  const TraktSettingsPanel({super.key});

  @override
  ConsumerState<TraktSettingsPanel> createState() => _TraktSettingsPanelState();
}

class _TraktSettingsPanelState extends ConsumerState<TraktSettingsPanel> {
  final _clientId = TextEditingController();
  final _authorizationPanel = GlobalKey();
  String _savedId = '';
  _Work? _work;
  bool _cancelled = false, _error = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    ref.listenManual(traktProvider, (previous, next) {
      final state = next.asData?.value;
      if (state == null) return;
      _updateClientId(state);
      final device = state.device;
      if (device != null &&
          _work == _Work.connect &&
          !_cancelled &&
          previous?.asData?.value.device?.userCode != device.userCode) {
        unawaited(_openAuthorization(device));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final panel = _authorizationPanel.currentContext;
          if (panel != null && !_cancelled) {
            unawaited(
              Scrollable.ensureVisible(
                panel,
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              ),
            );
          }
        });
      }
    }, fireImmediately: true);
  }

  void _updateClientId(TraktState state, {bool force = false}) {
    final wasSaved = _clientId.text == _savedId;
    _savedId = state.clientId;
    if ((force || wasSaved) && _clientId.text != _savedId) {
      _clientId.value = TextEditingValue(
        text: _savedId,
        selection: TextSelection.collapsed(offset: _savedId.length),
      );
    }
  }

  @override
  void dispose() {
    _clientId.dispose();
    super.dispose();
  }

  Future<void> _perform(
    _Work work,
    Future<String?> Function() action,
    String fallback,
  ) async {
    if (_work != null) return;
    setState(() {
      _work = work;
      _cancelled = false;
      _error = false;
      _message = null;
    });
    try {
      final message = await action();
      if (mounted && !_cancelled) {
        setState(() {
          _message = message;
          _error = false;
        });
      }
    } catch (error) {
      if (mounted && !_cancelled) {
        setState(() {
          _error = true;
          _message = error is SourceFailure ? error.message : fallback;
        });
      }
    } finally {
      if (mounted) setState(() => _work = null);
    }
  }

  Future<void> _saveClientId() => _perform(_Work.configure, () async {
    await ref.read(traktProvider.notifier).configure(_clientId.text.trim());
    if (mounted) {
      if (ref.read(traktProvider).asData?.value case final state?) {
        _updateClientId(state, force: true);
      }
    }
    return 'Trakt Client ID 已保存。';
  }, 'Trakt Client ID 保存失败，请重试。');

  Future<void> _connect() => _perform(_Work.connect, () async {
    await ref.read(traktProvider.notifier).connect();
    return mounted && ref.read(traktProvider).asData?.value.connected == true
        ? '已连接 Trakt。'
        : null;
  }, '无法连接 Trakt，请重试。');

  void _cancel() {
    setState(() {
      _cancelled = true;
      _error = false;
      _message = '已取消授权。';
    });
    ref.read(traktProvider.notifier).cancelConnect();
  }

  Future<void> _openAuthorization(TraktDeviceCode device) async {
    try {
      await ref.read(externalLinkOpenerProvider)(device.verificationUrl);
    } catch (_) {
      if (mounted &&
          !_cancelled &&
          ref.read(traktProvider).asData?.value.device?.userCode ==
              device.userCode) {
        setState(() {
          _error = true;
          _message = '无法打开浏览器，请使用授权地址手动完成连接。';
        });
      }
    }
  }

  Future<void> _copyCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) {
        setState(() {
          _message = '设备码已复制。';
          _error = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = '无法复制设备码，可选中后手动复制。';
          _error = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(traktProvider);
    return AppSettingsSection(
      title: 'Trakt 同步',
      subtitle: '同步已看和想看，并可从 Trakt 导入状态。',
      icon: Icons.sync_rounded,
      child: snapshot.when(
        loading: () => const SizedBox(
          height: 96,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        error: (_, _) => AppSettingsNotice(
          message: 'Trakt 设置读取失败。',
          error: true,
          actionLabel: '重试',
          onAction: () => ref.invalidate(traktProvider),
        ),
        data: (state) => ListenableBuilder(
          listenable: _clientId,
          builder: (context, _) => _configuration(state),
        ),
      ),
    );
  }

  Widget _configuration(TraktState state) {
    final busy = _work != null || state.connecting || state.importing;
    final entered = _clientId.text.trim();
    final draft = entered != state.clientId;
    final canSave = !busy && entered.isNotEmpty && draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        AppSettingsRow(
          title: 'Client ID',
          icon: Icons.key_outlined,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: AppSettingsTextField(
                  key: const ValueKey('trakt-client-id'),
                  controller: _clientId,
                  enabled: !busy,
                  hintText: 'Client ID',
                ),
              ),
              SourceSheetButton(
                key: const ValueKey('trakt-client-id-save'),
                label: '保存',
                onPressed: canSave ? _saveClientId : null,
              ),
            ],
          ),
        ),
        AppSettingsRow(
          title: '账号连接',
          icon: Icons.account_circle_outlined,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (state.connected) ...[
                const Text('已连接'),
                SourceSheetButton(
                  key: const ValueKey('trakt-disconnect'),
                  label: '断开',
                  icon: const Icon(Icons.link_off_rounded, size: 17),
                  outlined: true,
                  onPressed: busy
                      ? null
                      : () => _perform(_Work.disconnect, () async {
                          await ref.read(traktProvider.notifier).disconnect();
                          return '已断开 Trakt。';
                        }, '无法断开 Trakt，请重试。'),
                ),
              ] else
                SourceSheetButton(
                  key: const ValueKey('trakt-connect'),
                  label: state.connecting || _work == _Work.connect
                      ? '等待授权…'
                      : '连接 Trakt',
                  icon: const Icon(Icons.link_rounded, size: 17),
                  prominent: true,
                  onPressed: !busy && !draft && state.configured
                      ? _connect
                      : null,
                ),
              if (state.connecting || _work == _Work.connect)
                SourceSheetButton(
                  key: const ValueKey('trakt-cancel'),
                  label: '取消授权',
                  onPressed: _cancelled ? null : _cancel,
                ),
            ],
          ),
        ),
        if (state.device case final device? when !_cancelled)
          _authorization(device),
        if (state.connected) ...[
          AppSettingsRow(
            title: '启用同步',
            icon: Icons.sync_rounded,
            trailing: SourcePolicySwitch(
              key: const ValueKey('trakt-sync-enabled'),
              label: state.enabled ? '已启用' : '已关闭',
              value: state.enabled,
              onChanged: busy
                  ? null
                  : (enabled) => _perform(_Work.setEnabled, () async {
                      await ref
                          .read(traktProvider.notifier)
                          .setEnabled(enabled);
                      return null;
                    }, '无法保存 Trakt 同步设置，请重试。'),
            ),
          ),
          AppSettingsRow(
            title: '从 Trakt 导入',
            icon: Icons.download_outlined,
            subtitle: switch (state.lastSyncedAt) {
              final time? =>
                '上次同步 ${MaterialLocalizations.of(context).formatCompactDate(time.toLocal())} '
                    '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time.toLocal()))}',
              _ => null,
            },
            trailing: SourceSheetButton(
              key: const ValueKey('trakt-import'),
              label: state.importing ? '正在导入…' : '导入状态',
              prominent: true,
              onPressed: busy || !state.enabled
                  ? null
                  : () => _perform(_Work.importState, () async {
                      final count = await ref
                          .read(traktProvider.notifier)
                          .importState();
                      return '导入完成，处理了 $count 条状态。';
                    }, 'Trakt 状态导入失败，请重试。'),
            ),
          ),
        ],
        const AppSettingsDescription(
          text: '在 Trakt「My Apps」创建应用并填写 Client ID，Redirect URI 可填 urn:ietf:wg:oauth:2.0:oob。连接后在浏览器输入设备码完成授权，状态有差异时可在「同步冲突」中处理。',
        ),
        AppSettingsFeedbackSlot(
          message: _error ? _message : state.syncError ?? _message,
          error: _error || state.syncError != null,
        ),
      ],
    );
  }

  Widget _authorization(TraktDeviceCode device) => Column(
    key: _authorizationPanel,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Semantics(
        liveRegion: true,
        child: SelectableText('设备码 ${device.userCode}'),
      ),
      SelectableText(device.verificationUrl.toString()),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SourceSheetButton(
            label: '打开授权网页',
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            onPressed: () => _openAuthorization(device),
          ),
          SourceSheetButton(
            label: '复制设备码',
            icon: const Icon(Icons.copy_rounded, size: 16),
            onPressed: () => _copyCode(device.userCode),
          ),
        ],
      ),
    ],
  );
}
