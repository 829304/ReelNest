import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../application/async_tasks.dart';

const _channel = MethodChannel('reelnest/open_files');

/// Native events queue until the main shell attaches, including cold start.
void listenForOpenedFiles(
  Future<void> Function(String path, {Uint8List? securityBookmark})? open, {
  FutureOr<void> Function(Object)? onError,
}) {
  if (!Platform.isMacOS) return;
  if (open == null) {
    _channel.setMethodCallHandler(null);
    return;
  }
  final requests = SerialTaskQueue();
  Future<void> drain() async {
    try {
      final events = await _channel.invokeListMethod<Object?>('takePending');
      for (final event in events ?? const []) {
        if (event case {'path': final String path}) {
          try {
            await open(path, securityBookmark: event['bookmark'] as Uint8List?);
          } catch (error) {
            await onError?.call(error);
          }
        }
      }
    } on MissingPluginException {
      // Widget tests have no native runner.
    } on PlatformException catch (error) {
      await onError?.call(error);
    }
  }

  _channel.setMethodCallHandler((call) async {
    if (call.method == 'pending') await requests.run(drain);
  });
  unawaited(requests.run(drain));
}

Future<bool> showFinderError(String message) async {
  try {
    return await _channel.invokeMethod<bool>('showError', message) ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
