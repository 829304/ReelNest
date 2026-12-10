import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/app_form_dialog.dart';
import '../../../ui/widgets/settings_surfaces.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../application/vault_controller.dart';
import 'vault_page.dart';

class VaultSettings extends ConsumerStatefulWidget {
  const VaultSettings({super.key});

  @override
  ConsumerState<VaultSettings> createState() => _VaultSettingsState();
}

class _VaultSettingsState extends ConsumerState<VaultSettings> {
  bool _busy = false;
  String? _error;
  String? _notice;

  Future<void> _perform(
    Future<void> Function() action, {
    String? notice,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
      if (mounted) setState(() => _notice = notice);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is SourceFailure ? error.message : '保险库设置保存失败，请重试。';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(vaultProvider);
    final vault = value.asData?.value;
    return AppSettingsSection(
      key: const ValueKey('settings-section-vault'),
      title: '保险库',
      subtitle: '管理私密内容的名称和解锁密码。',
      icon: Icons.lock_outline_rounded,
      child: vault == null
          ? SizedBox(
              height: 220,
              child: value.hasError
                  ? Center(
                      child: AppSettingsNotice(
                        message: '无法读取保险库设置，请重试。',
                        error: true,
                        actionLabel: '重新读取',
                        onAction: () => ref.invalidate(vaultProvider),
                      ),
                    )
                  : const Center(
                      child: AppSettingsDescription(text: '正在读取保险库设置…'),
                    ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppSettingsDescription(text: '锁定时隐藏保险库内容。解锁后可浏览并播放影片。'),
                const AppSettingsDivider(),
                AppSettingsRow(
                  title: '保险库名称',
                  subtitle: vault.name,
                  icon: Icons.drive_file_rename_outline_rounded,
                  trailing: SourceSheetButton(
                    key: const ValueKey('vault-settings-rename'),
                    label: '修改名称',
                    outlined: true,
                    onPressed: _busy
                        ? null
                        : () => _rename(
                            ref.read(vaultProvider.notifier),
                            vault.name,
                          ),
                  ),
                ),
                const AppSettingsDivider(),
                AppSettingsRow(
                  title: '当前状态',
                  icon: vault.configured
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded,
                  trailing: _VaultStatusBadge(vault: vault),
                ),
                const AppSettingsDivider(),
                AppSettingsRow(
                  title: '密码操作',
                  subtitle: vault.configured && !vault.unlocked
                      ? '解锁后可更改或移除密码'
                      : '密码验证信息只保存在本机安全凭据中',
                  icon: Icons.key_rounded,
                  trailing: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      SourceSheetButton(
                        key: const ValueKey('vault-settings-pin'),
                        label: !vault.configured
                            ? '设置密码'
                            : vault.unlocked
                            ? '更新密码'
                            : '解锁',
                        prominent: !vault.configured || !vault.unlocked,
                        onPressed: _busy
                            ? null
                            : () => showVaultPinDialog(
                                context,
                                change: !vault.configured || vault.unlocked,
                              ),
                      ),
                      if (vault.unlocked) ...[
                        SourceSheetButton(
                          key: const ValueKey('vault-settings-lock'),
                          label: '立即锁定',
                          outlined: true,
                          onPressed: _busy
                              ? null
                              : () {
                                  ref.read(vaultProvider.notifier).lock();
                                  setState(() {
                                    _error = null;
                                    _notice = '保险库已锁定。';
                                  });
                                },
                        ),
                        SourceSheetButton(
                          key: const ValueKey('vault-settings-remove'),
                          label: '移除密码',
                          danger: true,
                          outlined: true,
                          onPressed: _busy
                              ? null
                              : () => _remove(ref.read(vaultProvider.notifier)),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                AppSettingsFeedbackSlot(
                  key: const ValueKey('vault-settings-feedback'),
                  message: _error ?? _notice,
                  busyLabel: _busy ? '正在保存…' : null,
                  error: _error != null,
                ),
              ],
            ),
    );
  }

  Future<void> _rename(VaultController controller, String current) async {
    final text = TextEditingController(text: current);
    final focus = FocusNode(debugLabel: 'vault-name');
    try {
      final next = await showDialog<String>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (context, update) {
            final valid = text.text.trim().isNotEmpty;
            void submit() {
              if (valid) Navigator.pop(dialog, text.text.trim());
            }

            return AppFormDialog(
              title: '保险库名称',
              subtitle: '此名称仅用于侧边栏和保险库页面。',
              leading: const Icon(Icons.drive_file_rename_outline_rounded),
              primaryLabel: '保存',
              primaryEnabled: valid,
              onPrimary: submit,
              content: SizedBox(
                width: 350,
                child: AppDialogTextField(
                  key: const ValueKey('vault-name-input'),
                  controller: text,
                  focusNode: focus,
                  autofocus: true,
                  label: '名称',
                  onChanged: (_) => update(() {}),
                  onSubmitted: (_) => submit(),
                ),
              ),
            );
          },
        ),
      );
      if (next != null && mounted) {
        await _perform(() => controller.rename(next), notice: '保险库名称已保存。');
      }
    } finally {
      text.dispose();
      focus.dispose();
    }
  }

  Future<void> _remove(VaultController controller) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const AppConfirmationDialog(
        title: '移除保险库密码？',
        message: '保险库将立即锁定。下次打开时需重新设置密码。私密媒体和播放记录不会被删除。',
        confirmLabel: '移除密码',
        destructive: true,
      ),
    );
    if (confirmed == true && mounted) {
      await _perform(controller.removePin, notice: '保险库密码已移除。');
    }
  }
}

class _VaultStatusBadge extends StatelessWidget {
  const _VaultStatusBadge({required this.vault});

  final VaultState vault;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final configured = vault.configured;
    final unlocked = vault.unlocked;
    final color = !configured
        ? const Color(0xFFFF9F45)
        : unlocked
        ? const Color(0xFF22B884)
        : palette.selectedTint;
    final label = !configured
        ? '未设置密码'
        : unlocked
        ? '已解锁'
        : '已锁定';
    return Container(
      key: const ValueKey('vault-settings-status'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: .22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            unlocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
