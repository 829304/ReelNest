import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../ui/theme/design_tokens.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_form_dialog.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/presentation/emby_detail_extras.dart';
import '../../sources/presentation/local_media_artwork.dart';
import '../application/vault_controller.dart';

const vaultPath = '/sources/vault';

bool vaultRouteVisible(BuildContext context, WidgetRef ref) {
  final unlocked = vaultProvider.select(
    (value) => value.asData?.value.unlocked == true,
  );
  ref.listen(unlocked, (previous, current) {
    final route = GoRouterState.of(context).uri.pathSegments;
    final activeVaultDescendant =
        route.length >= 2 && route.first == 'sources' && route[1] != 'vault';
    if (previous == true &&
        !current &&
        activeVaultDescendant &&
        ModalRoute.of(context)?.isCurrent == true) {
      context.go(vaultPath);
    }
  });
  return ref.watch(unlocked);
}

class VaultReturnPanel extends StatelessWidget {
  const VaultReturnPanel({super.key});

  @override
  Widget build(BuildContext context) => _VaultStage(
    child: _VaultMessage(
      icon: Icons.lock_outline_rounded,
      title: '保险库已锁定',
      message: '解锁后可继续浏览私密媒体。',
      action: SourceSheetButton(
        key: const ValueKey('vault-return'),
        label: '前往保险库',
        prominent: true,
        autofocus: true,
        onPressed: () => context.go(vaultPath),
      ),
    ),
  );
}

class VaultPage extends ConsumerWidget {
  const VaultPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultProvider);
    final vault = state.asData?.value;
    if (state.hasError) {
      return _VaultStage(
        child: _VaultMessage(
          icon: Icons.lock_reset_rounded,
          title: '无法读取保险库设置',
          message: sourceErrorMessage(state.error!),
          action: SourceSheetButton(
            key: const ValueKey('vault-retry'),
            label: '重新读取',
            prominent: true,
            autofocus: true,
            onPressed: () => ref.invalidate(vaultProvider),
          ),
        ),
      );
    }
    if (vault == null) {
      return const _VaultStage(
        child: _VaultMessage(
          icon: Icons.lock_clock_outlined,
          title: '正在读取保险库',
          message: '正在确认本机密码状态…',
          busy: true,
        ),
      );
    }
    return vault.unlocked
        ? _VaultUnlockedPage(vault: vault)
        : VaultAccessPanel(key: ValueKey('vault-access-${vault.configured}'));
  }
}

typedef _VaultMediaEntry = ({MediaSource source, IndexedMedia item});

final _vaultMediaGridProvider =
    FutureProvider.autoDispose<List<_VaultMediaEntry>>((ref) async {
      final sources = (await ref.watch(sourcesProvider.future))
          .where(
            (source) => source.mediaType == SourceMediaType.privateCollection,
          )
          .toList(growable: false);
      final entries = <_VaultMediaEntry>[];
      for (final source in sources) {
        var offset = 0;
        while (true) {
          final page = await ref.watch(
            sourceMediaProvider((sourceId: source.id, offset: offset)).future,
          );
          entries.addAll([
            for (final item in page.items) (source: source, item: item),
          ]);
          offset += page.items.length;
          if (page.items.isEmpty || offset >= page.total) break;
        }
      }
      entries.sort((left, right) {
        final modified = right.item.modified.compareTo(left.item.modified);
        return modified != 0
            ? modified
            : left.item.cardTitle.toLowerCase().compareTo(
                right.item.cardTitle.toLowerCase(),
              );
      });
      return entries;
    });

class _VaultUnlockedPage extends ConsumerWidget {
  const _VaultUnlockedPage({required this.vault});

  final VaultState vault;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final media = ref.watch(_vaultMediaGridProvider);
    return ColoredBox(
      color: palette.page,
      child: CustomScrollView(
        key: const PageStorageKey<String>('vault-unlocked-scroll'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              DesignTokens.pageHorizontal,
              DesignTokens.pageVertical,
              DesignTokens.pageHorizontal,
              20,
            ),
            sliver: SliverToBoxAdapter(
              child: _VaultHeader(
                title: vault.name,
                onLock: ref.read(vaultProvider.notifier).lock,
              ),
            ),
          ),
          ...media.when(
            skipLoadingOnReload: true,
            loading: () => const [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ],
            error: (error, _) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: _VaultMessage(
                  icon: Icons.folder_off_outlined,
                  title: '无法读取保险库媒体',
                  message: sourceErrorMessage(error),
                  onDark: false,
                  action: SourceSheetButton(
                    key: const ValueKey('vault-media-retry'),
                    label: '重试',
                    prominent: true,
                    onPressed: () => ref.invalidate(_vaultMediaGridProvider),
                  ),
                ),
              ),
            ],
            data: (entries) => entries.isEmpty
                ? [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _VaultMessage(
                        icon: Icons.video_library_outlined,
                        title: '暂无保险库媒体',
                        message: '添加媒体源时将分类设为保险库，扫描完成后会显示在这里。',
                        onDark: false,
                        action: SourceSheetButton(
                          key: const ValueKey('vault-manage-empty'),
                          label: '管理媒体源',
                          outlined: true,
                          onPressed: () => context.go('/sources'),
                        ),
                      ),
                    ),
                  ]
                : [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
                      sliver: SliverLayoutBuilder(
                        builder: (context, constraints) {
                          final columns =
                              ((constraints.crossAxisExtent + 20) / 170)
                                  .floor()
                                  .clamp(1, 100);
                          return SliverGrid.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 20,
                                  mainAxisSpacing: 30,
                                  childAspectRatio: 2 / 3,
                                ),
                            itemCount: entries.length,
                            itemBuilder: (itemContext, index) {
                              final entry = entries[index];
                              return LocalMediaCard(
                                key: ValueKey(
                                  'vault-media-${entry.item.identity.sourceId}-${entry.item.identity.localId}',
                                ),
                                source: entry.source,
                                item: entry.item,
                                badges: [
                                  entry.source.name,
                                  if (entry.item.year case final year?) '$year',
                                ],
                                onOpen: () => unawaited(
                                  openIndexedDetail(
                                    itemContext,
                                    entry.item.identity,
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

class _VaultHeader extends StatelessWidget {
  const _VaultHeader({required this.title, required this.onLock});

  final String title;
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 560;
      final heading = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 8),
          Text(
            '跨保险库来源浏览私密媒体。锁定后会立即隐藏内容并关闭私密播放。',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
      final actions = Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SourceSheetButton(
            key: const ValueKey('vault-manage-sources'),
            label: '管理媒体源',
            icon: const Icon(Icons.folder_outlined, size: 16),
            outlined: true,
            onPressed: () => context.go('/sources'),
          ),
          SourceSheetButton(
            key: const ValueKey('vault-lock-now'),
            label: '立即锁定',
            icon: const Icon(Icons.lock_outline_rounded, size: 16),
            autofocus: true,
            onPressed: onLock,
          ),
        ],
      );
      if (compact) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [heading, const SizedBox(height: 16), actions],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: heading),
          const SizedBox(width: 20),
          actions,
        ],
      );
    },
  );
}

class VaultAccessPanel extends ConsumerStatefulWidget {
  const VaultAccessPanel({super.key});

  @override
  ConsumerState<VaultAccessPanel> createState() => _VaultAccessPanelState();
}

class _VaultAccessPanelState extends ConsumerState<VaultAccessPanel> {
  static final _pinPattern = RegExp(r'^[0-9]{4,8}$');
  final _focusNode = FocusNode(debugLabel: 'vault-direct-pin');
  String _entry = '';
  String? _pendingNewPin;
  String? _error;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool _valid(String value) => _pinPattern.hasMatch(value);

  String? _digitFor(LogicalKeyboardKey key) {
    final digits = {
      LogicalKeyboardKey.digit0: '0',
      LogicalKeyboardKey.digit1: '1',
      LogicalKeyboardKey.digit2: '2',
      LogicalKeyboardKey.digit3: '3',
      LogicalKeyboardKey.digit4: '4',
      LogicalKeyboardKey.digit5: '5',
      LogicalKeyboardKey.digit6: '6',
      LogicalKeyboardKey.digit7: '7',
      LogicalKeyboardKey.digit8: '8',
      LogicalKeyboardKey.digit9: '9',
      LogicalKeyboardKey.numpad0: '0',
      LogicalKeyboardKey.numpad1: '1',
      LogicalKeyboardKey.numpad2: '2',
      LogicalKeyboardKey.numpad3: '3',
      LogicalKeyboardKey.numpad4: '4',
      LogicalKeyboardKey.numpad5: '5',
      LogicalKeyboardKey.numpad6: '6',
      LogicalKeyboardKey.numpad7: '7',
      LogicalKeyboardKey.numpad8: '8',
      LogicalKeyboardKey.numpad9: '9',
    };
    return digits[key];
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || _working) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _confirm(reportFailure: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      if (_entry.isNotEmpty) {
        setState(() {
          _entry = _entry.substring(0, _entry.length - 1);
          _error = null;
        });
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() {
        _entry = '';
        _error = null;
        _pendingNewPin = null;
      });
      return KeyEventResult.handled;
    }
    final digit = _digitFor(key);
    if (digit == null || _entry.length >= 8) return KeyEventResult.ignored;
    setState(() {
      _entry += digit;
      _error = null;
    });
    final configured = ref.read(vaultProvider).asData?.value.configured == true;
    if (configured && _valid(_entry)) {
      unawaited(_unlock(reportFailure: false));
    } else if (!configured &&
        _pendingNewPin != null &&
        _entry == _pendingNewPin &&
        _valid(_entry)) {
      unawaited(_createPin());
    }
    return KeyEventResult.handled;
  }

  void _confirm({required bool reportFailure}) {
    final configured = ref.read(vaultProvider).asData?.value.configured == true;
    if (configured) {
      if (!_valid(_entry)) {
        _report('请输入 4 到 8 位数字密码。');
        return;
      }
      unawaited(_unlock(reportFailure: reportFailure));
      return;
    }
    final pending = _pendingNewPin;
    if (pending == null) {
      if (!_valid(_entry)) {
        _report('请输入 4 到 8 位数字密码。');
        return;
      }
      setState(() {
        _pendingNewPin = _entry;
        _entry = '';
        _error = null;
      });
      return;
    }
    if (_entry != pending || !_valid(_entry)) {
      _report('两次输入的密码不一致，请重新确认。');
      return;
    }
    unawaited(_createPin());
  }

  Future<void> _unlock({required bool reportFailure}) async {
    if (_working) return;
    final pin = _entry;
    setState(() => _working = true);
    try {
      await ref.read(vaultProvider.notifier).unlock(pin);
    } catch (error) {
      if (!mounted) return;
      if (reportFailure) {
        _report(error is SourceFailure ? error.message : '保险库解锁失败，请重试。');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _createPin() async {
    if (_working || _pendingNewPin == null) return;
    final pin = _entry;
    setState(() => _working = true);
    try {
      await ref.read(vaultProvider.notifier).setPin(pin, _pendingNewPin!);
    } catch (error) {
      if (mounted) {
        _report(error is SourceFailure ? error.message : '保险库密码保存失败，请重试。');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _report(String message) {
    setState(() {
      _entry = '';
      _error = message;
    });
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultProvider).asData?.value;
    final configured = vault?.configured == true;
    final title = configured
        ? '${vault?.name ?? '保险库'}已锁定'
        : _pendingNewPin == null
        ? '设置保险库密码'
        : '再次输入密码';
    final subtitle = configured
        ? '直接输入 4 到 8 位数字密码；正确后会自动解锁，也可按 Enter 确认。'
        : _pendingNewPin == null
        ? '输入 4 到 8 位数字密码后按 Enter 进入确认。密码验证信息只保存在本机。'
        : '再次输入刚才的 ${_pendingNewPin!.length} 位密码，匹配后会立即完成设置并解锁。';
    return _VaultStage(
      onTap: _focusNode.requestFocus,
      child: Focus(
        key: const ValueKey('vault-direct-pin-focus'),
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKey,
        child: Semantics(
          textField: true,
          obscured: true,
          label: configured ? '保险库密码' : '设置保险库密码',
          value: '已输入 ${_entry.length} 位',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF2E90FA), Color(0xFF6B5CFF)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x662E90FA),
                      blurRadius: 25,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: Icon(
                  configured ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 38,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 26),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0x99FFFFFF),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              _VaultPinDots(count: _entry.length, working: _working),
              SizedBox(
                height: 58,
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : DesignTokens.fastMotion,
                  child: _error == null
                      ? const SizedBox.shrink()
                      : Padding(
                          key: ValueKey(_error),
                          padding: const EdgeInsets.only(top: 14),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFFF7890),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ),
              Text(
                'Backspace 删除 · Esc 清空 · Enter 确认',
                style: const TextStyle(
                  color: Color(0x73FFFFFF),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VaultPinDots extends StatelessWidget {
  const _VaultPinDots({required this.count, required this.working});

  final int count;
  final bool working;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: working ? .52 : 1,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : DesignTokens.fastMotion,
    child: Row(
      key: const ValueKey('vault-pin-dots'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < (count < 4 ? 4 : count); index++) ...[
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : DesignTokens.fastMotion,
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: index < count ? Colors.white : Colors.transparent,
              border: Border.all(
                color: Colors.white.withValues(
                  alpha: index < count ? .92 : .34,
                ),
                width: 2,
              ),
            ),
          ),
          if (index < (count < 4 ? 4 : count) - 1) const SizedBox(width: 12),
        ],
      ],
    ),
  );
}

Future<void> showVaultPinDialog(BuildContext context, {required bool change}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _VaultPinDialog(change: change),
    );

class _VaultPinDialog extends ConsumerStatefulWidget {
  const _VaultPinDialog({required this.change});

  final bool change;

  @override
  ConsumerState<_VaultPinDialog> createState() => _VaultPinDialogState();
}

class _VaultPinDialogState extends ConsumerState<_VaultPinDialog> {
  static final _pattern = RegExp(r'^[0-9]{4,8}$');
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  final _pinFocus = FocusNode(debugLabel: 'vault-dialog-pin');
  final _confirmationFocus = FocusNode(debugLabel: 'vault-dialog-confirmation');
  bool _working = false;
  String? _error;

  bool get _valid =>
      _pattern.hasMatch(_pin.text) &&
      (!widget.change || _pin.text == _confirmation.text);

  @override
  void dispose() {
    _pin.dispose();
    _confirmation.dispose();
    _pinFocus.dispose();
    _confirmationFocus.dispose();
    super.dispose();
  }

  void _changed(String _) {
    setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_working || !_valid) return;
    setState(() {
      _working = true;
      _error = null;
    });
    final controller = ref.read(vaultProvider.notifier);
    try {
      if (widget.change) {
        await controller.setPin(_pin.text, _confirmation.text);
      } else {
        await controller.unlock(_pin.text);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        _pin.clear();
        _confirmation.clear();
        setState(() {
          _working = false;
          _error = error is SourceFailure ? error.message : '保险库操作失败，请重试。';
        });
        _pinFocus.requestFocus();
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    FocusNode focus,
    String label, {
    required TextInputAction action,
    required ValueChanged<String>? onSubmitted,
  }) => AppDialogTextField(
    controller: controller,
    focusNode: focus,
    label: label,
    autofocus: identical(controller, _pin),
    enabled: !_working,
    obscureText: true,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(8),
    ],
    onChanged: _changed,
    onSubmitted: onSubmitted,
    textInputAction: action,
    error: _error != null,
  );

  @override
  Widget build(BuildContext context) => AppFormDialog(
    title: widget.change ? '设置保险库密码' : '解锁保险库',
    subtitle: widget.change ? '使用 4 到 8 位数字保护私密媒体。' : '输入密码以访问私密媒体。',
    leading: Icon(widget.change ? Icons.password_rounded : Icons.lock_open),
    primaryLabel: widget.change ? '保存' : '解锁',
    primaryKey: const ValueKey('vault-dialog-submit'),
    primaryEnabled: _valid,
    busy: _working,
    onPrimary: _submit,
    content: SizedBox(
      width: 350,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(
            _pin,
            _pinFocus,
            '密码（4 到 8 位数字）',
            action: widget.change ? TextInputAction.next : TextInputAction.done,
            onSubmitted: widget.change
                ? (_) => _confirmationFocus.requestFocus()
                : (_) => _submit(),
          ),
          if (widget.change) ...[
            const SizedBox(height: 12),
            _field(
              _confirmation,
              _confirmationFocus,
              '再次输入密码',
              action: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
          ],
          AppDialogFeedbackSlot(message: _error, error: _error != null),
        ],
      ),
    ),
  );
}

class _VaultStage extends StatelessWidget {
  const _VaultStage({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1A2236), Color(0xFF0E1322)],
      ),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 48,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _VaultMessage extends StatelessWidget {
  const _VaultMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.busy = false,
    this.onDark = true,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool busy;
  final bool onDark;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        icon,
        size: 52,
        color: onDark
            ? Colors.white.withValues(alpha: .88)
            : Theme.of(context).colorScheme.primary,
      ),
      const SizedBox(height: 18),
      Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: onDark
              ? Colors.white
              : Theme.of(context).colorScheme.onSurface,
          fontSize: 23,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: onDark
              ? const Color(0xA3FFFFFF)
              : Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
      SizedBox(
        height: 70,
        child: Center(
          child: busy
              ? SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: onDark
                        ? Colors.white
                        : Theme.of(context).colorScheme.primary,
                  ),
                )
              : action,
        ),
      ),
    ],
  );
}
