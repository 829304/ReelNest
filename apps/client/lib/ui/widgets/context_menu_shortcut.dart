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

/// showMenu uses distances from the navigator's overlay, including when the
/// current route lives in a nested navigator inside the desktop shell.
RelativeRect contextMenuPosition(BuildContext context, Offset globalPosition) {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final local = overlay.globalToLocal(globalPosition);
  final point = Offset(
    local.dx.clamp(0.0, overlay.size.width),
    local.dy.clamp(0.0, overlay.size.height),
  );
  return RelativeRect.fromSize(point & Size.zero, overlay.size);
}

PopupMenuItem<String> appContextItem({
  required String value,
  required String label,
  required IconData icon,
  bool destructive = false,
  Key? iconKey,
}) => PopupMenuItem<String>(
  value: value,
  height: 36,
  child: Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            key: iconKey,
            size: 17,
            color: destructive ? colors.error : colors.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              style: destructive ? TextStyle(color: colors.error) : null,
            ),
          ),
        ],
      );
    },
  ),
);
