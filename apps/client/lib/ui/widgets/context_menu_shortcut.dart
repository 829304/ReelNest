import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Desktop-standard keyboard entry for a context menu. The focused poster
/// keeps focus after the menu closes, matching secondary-click behavior.
class ContextMenuShortcut extends StatelessWidget {
  const ContextMenuShortcut({
    this.controller,
    required this.child,
    this.onOpen,
    super.key,
  }) : assert(controller != null || onOpen != null);
  final MenuController? controller;
  final Widget child;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.f10, shift: true):
          _OpenContextMenuIntent(),
      SingleActivator(LogicalKeyboardKey.contextMenu): _OpenContextMenuIntent(),
    },
    child: Actions(
      actions: {
        _OpenContextMenuIntent: CallbackAction<_OpenContextMenuIntent>(
          onInvoke: (_) {
            (onOpen ?? controller!.open)();
            return null;
          },
        ),
      },
      child: child,
    ),
  );
}

class _OpenContextMenuIntent extends Intent {
  const _OpenContextMenuIntent();
}
