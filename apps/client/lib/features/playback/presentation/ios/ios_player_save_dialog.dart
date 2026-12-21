import 'package:flutter/cupertino.dart';

/// Shared close-flow prompt when the local playback progress could not be
/// saved. Returns `'retry'` or `'discard'`, or null if dismissed.
Future<String?> showIosPlayerSaveFailureDialog(BuildContext context) =>
    showCupertinoDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => CupertinoAlertDialog(
        key: const ValueKey('ios-player-save-error'),
        title: const Text('进度保存失败'),
        content: const Text('本地播放进度未能保存。可以重试，或放弃本次进度并退出。'),
        actions: [
          CupertinoDialogAction(
            key: const ValueKey('ios-player-save-retry'),
            onPressed: () => Navigator.of(dialogContext).pop('retry'),
            child: const Text('重试'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('ios-player-save-discard'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: const Text('放弃进度并退出'),
          ),
        ],
      ),
    );
