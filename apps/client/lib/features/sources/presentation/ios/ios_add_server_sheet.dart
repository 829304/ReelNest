import 'package:flutter/cupertino.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/remote_source_rules.dart';
import '../media_server_brand_mark.dart';

const iosSupportedRemoteSourceKinds = supportedRemoteSourceKinds;

/// Presents the iOS server picker. Only the remote video platforms supported
/// on iOS are listed; local folders, URL sources, FTP and network mounts stay
/// hidden on this platform.
Future<MediaSourceKind?> showIosAddServerSheet(BuildContext context) =>
    showCupertinoModalPopup<MediaSourceKind>(
      context: context,
      barrierColor: const Color(0x8C000000),
      builder: (_) => const _IosAddServerSheet(),
    );

class _IosAddServerSheet extends StatelessWidget {
  const _IosAddServerSheet();

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return IosBottomSheetPanel(
      title: '添加媒体服务器',
      subtitle: '选择要连接的远程视频平台',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in iosSupportedRemoteSourceKinds) ...[
            _IosServerChoice(
              key: ValueKey('ios-server-option-${kind.name}'),
              kind: kind,
              onTap: () => Navigator.of(context).pop(kind),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 4),
          Text('仅接入远程视频服务器；本地文件与其他来源不在 iOS 提供。', style: IosText.caption(p)),
          const SizedBox(height: 10),
          Center(
            child: IosSecondaryButton(
              key: const ValueKey('ios-add-server-cancel'),
              label: '取消',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

class _IosServerChoice extends StatelessWidget {
  const _IosServerChoice({required this.kind, required this.onTap, super.key});

  final MediaSourceKind kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final brandColor = mediaServerBrandColor(kind);
    final description = switch (kind) {
      MediaSourceKind.emby => '使用服务器地址与账号登录 Emby',
      MediaSourceKind.jellyfin => '使用服务器地址与账号登录 Jellyfin',
      MediaSourceKind.plex => '使用服务器地址与 Plex Token 连接',
      _ => '',
    };
    return IosCard(
      onTap: onTap,
      semanticLabel: '添加 ${kind.label} 服务器',
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: brandColor.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: MediaServerBrandMark(kind: kind, size: 22),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind.label,
                  style: IosText.callout(p)
                      .copyWith(fontWeight: FontWeight.w600, height: 1.2),
                ),
                const SizedBox(height: 2),
                Text(description, style: IosText.caption(p)),
              ],
            ),
          ),
          Icon(CupertinoIcons.chevron_right, size: 14, color: p.tertiaryLabel),
        ],
      ),
    );
  }
}
