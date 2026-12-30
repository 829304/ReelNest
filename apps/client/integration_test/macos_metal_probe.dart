// Isolated macOS Release diagnostics. Device-wide allocations for this app
// include render targets and the player, not just decoded artwork.
import 'dart:ffi';

import 'package:ffi/ffi.dart';

class MetalProbe {
  MetalProbe._(this._device, this._selector, this._read, this._release);

  final Pointer<Void> _device, _selector;
  final int Function(Pointer<Void>, Pointer<Void>) _read;
  final void Function(Pointer<Void>) _release;

  static MetalProbe? open() {
    final lib = DynamicLibrary.process();
    final selector = lib
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('sel_registerName');
    final read = lib
        .lookupFunction<
          UintPtr Function(Pointer<Void>, Pointer<Void>),
          int Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    final release = lib
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('objc_release');
    final name = 'currentAllocatedSize'.toNativeUtf8();
    try {
      final sel = selector(name);
      final device = lib
          .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'MTLCreateSystemDefaultDevice',
          )();
      if (device == nullptr) return null;
      return MetalProbe._(device, sel, read, release);
    } finally {
      malloc.free(name);
    }
  }

  int get bytes => _read(_device, _selector);
  void dispose() => _release(_device);
}
