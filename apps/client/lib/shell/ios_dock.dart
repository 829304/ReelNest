import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the floating iOS dock is collapsed to the compact home button.
///
/// Home scrolls down to collapse it and returns to the top to expand it again.
final iosDockCollapsedProvider = NotifierProvider<IosDockCollapsed, bool>(
  IosDockCollapsed.new,
);

class IosDockCollapsed extends Notifier<bool> {
  @override
  bool build() => false;

  void collapse() {
    if (!state) state = true;
  }

  void expand() {
    if (state) state = false;
  }
}

/// Coordinates the dock's expanded home tap with the home page's scroll view.
final iosHomeScrollToTopProvider = Provider<IosHomeScrollToTop>(
  (ref) => IosHomeScrollToTop(),
);

class IosHomeScrollToTop {
  VoidCallback? _handler;

  void attach(VoidCallback handler) => _handler = handler;

  void detach() => _handler = null;

  void request() => _handler?.call();
}
