import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

/// Uses a second client handle on the same player so MediaKit keeps ownership
/// of its event queue. The hook runs before mpv creates the successor decoder.
class MusicGaplessEvents {
  MusicGaplessEvents(
    this._player, {
    required this.onPreloaded,
    required this.onStarted,
    required this.onFileLoaded,
    required this.onEnded,
  }) {
    final binding = _player.mpv;
    final handle = binding.mpv_create_weak_client(_player.ctx, nullptr);
    if (handle == nullptr) {
      throw StateError('Cannot observe music gapless output');
    }
    final name = 'on_preloaded'.toNativeUtf8();
    try {
      final status = binding.mpv_hook_add(handle, 0, name.cast(), 0);
      if (status < 0) throw StateError('Cannot install music gapless hook');
    } catch (_) {
      binding.mpv_destroy(handle);
      rethrow;
    } finally {
      calloc.free(name);
    }
    _handle = handle;
    _wake = NativeCallable<Void Function(Pointer<Void>)>.listener(_wakeup);
    binding.mpv_set_wakeup_callback(handle, _wake.nativeFunction, nullptr);
  }

  final NativePlayer _player;
  final void Function() onPreloaded;
  final void Function(int entry) onStarted;
  final void Function() onFileLoaded;
  final void Function(int entry, int reason) onEnded;
  Pointer<mpv.mpv_handle> _handle = nullptr;
  late final NativeCallable<Void Function(Pointer<Void>)> _wake;

  void _wakeup(Pointer<Void> _) => _drain();

  void _drain() {
    final handle = _handle;
    if (handle == nullptr) return;
    final binding = _player.mpv;
    while (_handle == handle) {
      final event = binding.mpv_wait_event(handle, 0).ref;
      switch (event.event_id) {
        case mpv.mpv_event_id.MPV_EVENT_NONE:
        case mpv.mpv_event_id.MPV_EVENT_SHUTDOWN:
          return;
        case mpv.mpv_event_id.MPV_EVENT_START_FILE:
          onStarted(
            event.data.cast<mpv.mpv_event_start_file>().ref.playlist_entry_id,
          );
        case mpv.mpv_event_id.MPV_EVENT_FILE_LOADED:
          onFileLoaded();
        case mpv.mpv_event_id.MPV_EVENT_END_FILE:
          final end = event.data.cast<mpv.mpv_event_end_file>().ref;
          onEnded(end.playlist_entry_id, end.reason);
        case mpv.mpv_event_id.MPV_EVENT_HOOK:
          final id = event.data.cast<mpv.mpv_event_hook>().ref.id;
          try {
            onPreloaded();
          } finally {
            binding.mpv_hook_continue(handle, id);
          }
      }
    }
  }

  bool setProperty(String property, String value) {
    final name = property.toNativeUtf8();
    final data = value.toNativeUtf8();
    try {
      return _player.mpv.mpv_set_property_string(
            _handle,
            name.cast(),
            data.cast(),
          ) >=
          0;
    } finally {
      calloc.free(name);
      calloc.free(data);
    }
  }

  bool command(List<String> arguments) {
    final array = calloc<Pointer<Int8>>(arguments.length + 1);
    try {
      for (var i = 0; i < arguments.length; i++) {
        array[i] = arguments[i].toNativeUtf8().cast();
      }
      return _player.mpv.mpv_command(_handle, array) >= 0;
    } finally {
      for (var i = 0; i < arguments.length; i++) {
        calloc.free(array[i]);
      }
      calloc.free(array);
    }
  }

  void close() {
    final handle = _handle;
    if (handle == nullptr) return;
    _handle = nullptr;
    _player.mpv.mpv_set_wakeup_callback(handle, nullptr, nullptr);
    _player.mpv.mpv_destroy(handle);
    _wake.close();
  }
}
