import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/ios/ios_components.dart';
import '../../../ui/ios/ios_theme.dart';
import '../application/ratings_providers.dart';

/// iOS settings section for external platform ratings (MDBList user key).
class IosRatingsSettingsSection extends ConsumerStatefulWidget {
  const IosRatingsSettingsSection({required this.decoration, super.key});

  final BoxDecoration decoration;

  @override
  ConsumerState<IosRatingsSettingsSection> createState() =>
      _IosRatingsSettingsSectionState();
}

class _IosRatingsSettingsSectionState
    extends ConsumerState<IosRatingsSettingsSection> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _message(Object error) {
    final text = error.toString();
    return text.isEmpty ? '操作失败，请重试。' : text.replaceFirst('SourceFailure: ', '');
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveAndTest() => _run(() async {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      throw '请先输入 MDBList API Key。';
    }
    await ref.read(ratingsServiceProvider).validateKey(value);
    await ref.read(ratingsSettingsRepositoryProvider).saveCredential(value);
    if (!mounted) return;
    _controller.clear();
    ref.invalidate(ratingsCredentialProvider);
    ref.invalidate(mediaRatingsProvider);
    setState(() => _notice = '已保存并通过连接测试。');
  });

  Future<void> _testSaved() => _run(() async {
    final value = (await ref.read(ratingsSettingsRepositoryProvider).credential())
        .trim();
    if (value.isEmpty) throw '尚未配置 MDBList API Key。';
    await ref.read(ratingsServiceProvider).validateKey(value);
    if (mounted) setState(() => _notice = '连接测试成功。');
  });

  Future<void> _clear() => _run(() async {
    await ref.read(ratingsSettingsRepositoryProvider).clearCredential();
    if (!mounted) return;
    ref.invalidate(ratingsCredentialProvider);
    ref.invalidate(mediaRatingsProvider);
    setState(() => _notice = '已清除 MDBList API Key。');
  });

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final credentials = ref.watch(ratingsCredentialProvider);
    final hasKey = credentials.value?.trim().isNotEmpty == true;
    return CupertinoListSection.insetGrouped(
      backgroundColor: p.background,
      decoration: widget.decoration,
      separatorColor: p.separator.withValues(alpha: .6),
      header: Text('评分', style: IosText.caption(p)),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.star_fill, size: 20, color: p.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('平台评分数据源', style: IosText.callout(p)),
                  ),
                  Text(
                    hasKey ? '已配置' : '未配置',
                    style: IosText.footnote(
                      p,
                      color: hasKey ? p.success : p.secondaryLabel,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '使用你自己的 MDBList API Key 显示 IMDb、Trakt、Rotten Tomatoes 评分；未配置时评分行自动隐藏。',
                style: IosText.footnote(p),
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                key: const ValueKey('ios-ratings-key-input'),
                controller: _controller,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.visiblePassword,
                placeholder: hasKey
                    ? '输入新的 MDBList API Key 以替换'
                    : '输入 MDBList API Key',
                placeholderStyle: IosText.subhead(p, color: p.tertiaryLabel),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                style: IosText.subhead(p, color: p.label),
                decoration: BoxDecoration(
                  color: p.fill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.separator.withValues(alpha: .7),
                    width: .6,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  CupertinoButton(
                    key: const ValueKey('ios-ratings-key-save'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 36),
                    color: p.accent,
                    disabledColor: p.accent.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(10),
                    onPressed: _busy ? null : _saveAndTest,
                    child: Text(
                      _busy ? '正在验证…' : '保存并测试',
                      style: IosText.caption(
                        p,
                      ).copyWith(color: p.onAccent, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (hasKey)
                    CupertinoButton(
                      key: const ValueKey('ios-ratings-key-test'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 36),
                      onPressed: _busy ? null : _testSaved,
                      child: Text(
                        '测试连接',
                        style: IosText.caption(
                          p,
                        ).copyWith(color: p.accent, fontWeight: FontWeight.w600),
                      ),
                    ),
                  if (hasKey)
                    CupertinoButton(
                      key: const ValueKey('ios-ratings-key-clear'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 36),
                      onPressed: _busy ? null : _clear,
                      child: Text(
                        '清除',
                        style: IosText.caption(
                          p,
                        ).copyWith(color: p.destructive, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                IosNotice(kind: IosNoticeKind.error, message: _error!),
              ],
              if (_notice != null) ...[
                const SizedBox(height: 8),
                IosNotice(kind: IosNoticeKind.success, message: _notice!),
              ],
              const SizedBox(height: 8),
              Text(
                '评分数据由 MDBList 提供（IMDb、Trakt、Rotten Tomatoes）。',
                style: IosText.caption(p),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
