import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/context_menu_shortcut.dart';
import '../application/source_providers.dart';

/// Each card owns one menu and serializes its commands. Source-specific
/// eligibility, targets and server writebacks stay in the concrete menu.
abstract class VideoMenuState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  final menuController = MenuController();
  bool _busy = false;

  Future<void> runAction(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get busy => _busy;

  Widget menuTarget(Widget child) => ContextMenuShortcut(
    controller: menuController,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (event) =>
          menuController.open(position: event.localPosition),
      child: child,
    ),
  );
}
