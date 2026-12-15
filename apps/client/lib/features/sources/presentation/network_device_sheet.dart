import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/ftp_location.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/source_options.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/app_sheet.dart';
import '../../../ui/widgets/source_sheet_frame.dart';
import '../../../ui/widgets/source_icons.dart';
import '../../../ui/widgets/source_policy_switch.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/ftp_providers.dart';
import '../application/network_device_providers.dart';
import '../application/source_providers.dart';
import 'ftp_directory_sheet.dart';
import 'media_type_grid_picker.dart';
import 'source_behavior_settings_panel.dart';
import 'source_wizard_steps.dart';

typedef NetworkDeviceDirectoryPicker = Future<String?> Function(
  String initialDirectory,
);

final networkDeviceDirectoryPickerProvider =
    Provider<NetworkDeviceDirectoryPicker>(
      (_) =>
          (initialDirectory) => getDirectoryPath(
            initialDirectory: initialDirectory,
            confirmButtonText: '选择目录',
          ),
    );

enum _NetworkDeviceStep { configure, settings }

class NetworkDeviceAddSheet extends ConsumerStatefulWidget {
  const NetworkDeviceAddSheet({super.key});

  @override
  ConsumerState<NetworkDeviceAddSheet> createState() =>
      _NetworkDeviceAddSheetState();
}

class _NetworkDeviceAddSheetState extends ConsumerState<NetworkDeviceAddSheet> {
  final _address = TextEditingController(text: 'smb://');
  final _username = TextEditingController();
  final _password = TextEditingController();
  _NetworkDeviceStep _step = _NetworkDeviceStep.configure;
  SourceMediaType _mediaType = SourceMediaType.auto;
  bool _anonymous = true;
  bool _autoScan = true;
  bool _metadata = true;
  bool _health = true;
  bool _preferWrite = false;
  bool _busy = false;
  String? _error;

  bool get _isFtp => switch (Uri.tryParse(_address.text.trim())?.scheme) {
    'ftp' || 'ftps' => true,
    _ => false,
  };
  bool get _allowsWritePolicy =>
      SourceBehaviorSettingsPanel.supportsWritePolicy(
        _isFtp ? MediaSourceKind.ftp : MediaSourceKind.networkDevice,
        _mediaType,
      );

  @override
  void dispose() {
    _address.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _next() {
    try {
      if (_isFtp) {
        FtpLocation.parse(_address.text);
      } else {
        SmbLocation.parse(_address.text);
      }
      setState(() {
        if (_isFtp && _mediaType == SourceMediaType.privateCollection) {
          _mediaType = SourceMediaType.auto;
        }
        _step = _NetworkDeviceStep.settings;
        _error = null;
      });
    } catch (error) {
      setState(() => _error = sourceErrorMessage(error));
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final username = _anonymous ? null : _username.text;
      final password = _anonymous ? null : _password.text;
      final options = SourceOptions(
        autoScan: _autoScan,
        includeInMetadataFetch:
            _mediaType != SourceMediaType.homeVideo && _metadata,
        includeInHealthCheck: _health,
        preferMetadataWriteToSource: _allowsWritePolicy && _preferWrite,
      );
      final source = _isFtp
          ? await _addFtp(username, password, options)
          : await _addSmb(username, password, options);
      if (mounted && source != null) Navigator.pop(context, source);
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<MediaSource?> _addSmb(
    String? username,
    String? password,
    SourceOptions options,
  ) async {
    final location = SmbLocation.parse(_address.text);
    final mac = ref.read(macosNetworkShareProvider);
    final initialDirectory = mac == null
        ? await ref
              .read(networkDeviceProvider)
              .connect(location, username: username, password: password)
        : await mac.mount(location, username: username, password: password);
    if (!mounted) return null;
    final directory = await ref.read(networkDeviceDirectoryPickerProvider)(
      initialDirectory,
    );
    if (!mounted || directory == null) return null;
    if (mac != null) {
      final selected = await mac.validate(initialDirectory, directory);
      if (!mounted) return null;
      return ref
          .read(sourceRepositoryProvider)
          .add(
            kind: MediaSourceKind.mountedNas,
            name: 'SMB ${location.host}',
            location: selected,
            mediaType: _mediaType,
            options: options,
          );
    }
    final service = ref.read(networkDeviceProvider);
    return service.add(
      location,
      directory: directory,
      username: username,
      password: password,
      mediaType: _mediaType,
      options: options,
    );
  }

  Future<MediaSource?> _addFtp(
    String? username,
    String? password,
    SourceOptions options,
  ) async {
    final location = FtpLocation.parse(_address.text);
    final service = ref.read(ftpSourceRepositoryProvider);
    final directory = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FtpDirectorySheet(
        initialLocation: location,
        browse: (address) =>
            service.browse(address, username: username, password: password),
      ),
    );
    if (!mounted || directory == null) return null;
    return service.add(
      directory,
      username: username,
      password: password,
      mediaType: _mediaType,
      options: options,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final settings = _step == _NetworkDeviceStep.settings;
    return SourceSheetFrame(
      title: '添加媒体源',
      subtitle: settings ? '确认扫描、健康检查和元数据策略。' : '填写网络设备地址，连接后选择扫描目录。',
      busy: _busy,
      actions: [
        SourceSheetButton(
          label: settings ? '上一步' : '取消',
          outlined: true,
          onPressed: _busy
              ? null
              : () {
                  if (settings) {
                    setState(() {
                      _step = _NetworkDeviceStep.configure;
                      _error = null;
                    });
                  } else {
                    Navigator.pop(context);
                  }
                },
        ),
        SourceSheetButton(
          key: const ValueKey('network-device-primary-action'),
          label: _busy
              ? '正在连接…'
              : settings
              ? '连接并选择目录'
              : '下一步',
          prominent: true,
          icon: SourceLineIcon(
            settings ? SourceGlyph.server : SourceGlyph.chevronRight,
            size: 13,
          ),
          onPressed: _busy
              ? null
              : settings
              ? () => unawaited(_submit())
              : _next,
        ),
      ],
      children: [
        SourceWizardSteps(
          key: const ValueKey('network-device-wizard-steps'),
          current: settings ? 2 : 1,
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: settings ? _settingsStep(palette) : _configureStep(palette),
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          AppInlineNotice(
            message: _isFtp ? '正在处理网络设备连接…' : '正在连接 SMB 共享，请稍候…',
            kind: AppFeedbackKind.information,
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          AppInlineNotice(
            key: const ValueKey('network-device-error'),
            message: _error!,
            kind: AppFeedbackKind.error,
          ),
        ],
      ],
    );
  }

  Widget _configureStep(SourceSheetPalette palette) => Column(
    key: const ValueKey('network-device-connect-step'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSheetSection(
        title: '网络地址',
        subtitle: '填写 SMB、FTP 或 FTPS 地址及登录方式。',
        icon: const Icon(Icons.lan_outlined, size: 17),
        colors: palette.section,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _field(
              _address,
              'smb://nas.local/Media 或 ftps://nas.local/Media',
              const ValueKey('network-device-address'),
              onChanged: (_) => setState(() => _error = null),
            ),
            KeyedSubtree(
              key: const ValueKey('network-device-anonymous'),
              child: SourcePolicySwitch(
                label: '匿名登录',
                value: _anonymous,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _anonymous = value),
              ),
            ),
            if (!_anonymous) ...[
              _field(
                _username,
                '用户名',
                const ValueKey('network-device-username'),
              ),
              _field(
                _password,
                '密码',
                const ValueKey('network-device-password'),
                password: true,
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      AppSheetSection(
        title: '分类',
        subtitle: '决定内容归入哪个媒体库分类。',
        icon: const SourceLineIcon(SourceGlyph.grid, size: 17),
        colors: palette.section,
        child: MediaTypeGridPicker(
          selection: _mediaType,
          allowPrivateCollection: !_isFtp,
          onChanged: _busy
              ? null
              : (value) => setState(() => _mediaType = value),
        ),
      ),
      const SizedBox(height: 14),
      AppInfoNote(
        text: ref.watch(macosNetworkShareProvider) != null
            ? 'SMB 通过 macOS 挂载后选择共享目录，FTP 和 FTPS 可在 ReelNest 中直接浏览。'
            : 'SMB 通过 Windows 选择共享目录，FTP 和 FTPS 可在 ReelNest 中直接浏览。',
        icon: Icon(Icons.lan_outlined, size: 12, color: palette.selectedTint),
        surface: palette.staticSurface,
        border: palette.border,
        iconTint: palette.selectedTint,
        textColor: palette.secondary,
      ),
    ],
  );

  Widget _settingsStep(SourceSheetPalette palette) => Column(
    key: const ValueKey('network-device-settings-step'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSheetSection(
        title: '参与策略',
        subtitle: '控制此媒体源是否参与自动扫描、元数据拉取和健康检查。',
        icon: const SourceLineIcon(SourceGlyph.sliders, size: 17),
        colors: palette.section,
        child: SourceBehaviorSettingsPanel(
          mediaType: _mediaType,
          autoScan: _autoScan,
          includeInMetadataFetch: _metadata,
          includeInHealthCheck: _health,
          preferMetadataWriteToSource: _preferWrite,
          showWritePolicy: _allowsWritePolicy,
          onAutoScanChanged: _busy
              ? null
              : (value) => setState(() => _autoScan = value),
          onMetadataChanged: _busy
              ? null
              : (value) => setState(() {
                  _metadata = value;
                  if (!value) _preferWrite = false;
                }),
          onHealthChanged: _busy
              ? null
              : (value) => setState(() => _health = value),
          onWriteChanged: _busy
              ? null
              : (value) => setState(() => _preferWrite = value),
        ),
      ),
      const SizedBox(height: 14),
      AppInfoNote(
        text: '这些设置会随网络设备媒体源一起保存；登录凭据仅保存在本机安全存储中。',
        icon: SourceLineIcon(
          SourceGlyph.sliders,
          size: 11,
          color: palette.selectedTint,
        ),
        surface: palette.staticSurface,
        border: palette.border,
        iconTint: palette.selectedTint,
        textColor: palette.secondary,
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String hint,
    Key key, {
    bool password = false,
    ValueChanged<String>? onChanged,
  }) => TextField(
    key: key,
    controller: controller,
    onChanged: onChanged,
    enabled: !_busy,
    obscureText: password,
    autocorrect: false,
    enableSuggestions: false,
    style: const TextStyle(fontSize: 13),
    decoration: InputDecoration(
      hintText: hint,
      filled: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
