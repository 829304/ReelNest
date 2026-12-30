import 'package:flutter/services.dart';

import '../features/playback/domain/video_screenshot.dart';

abstract interface class IosScreenshotSaver {
  Future<void> saveToPhotos(Uint8List png);
}

/// Saves player screenshots to the system photo library through the iOS
/// runner. Safe failure messages never include native paths or error text.
class PlatformIosScreenshotSaver implements IosScreenshotSaver {
  const PlatformIosScreenshotSaver([
    this.channel = const MethodChannel('reelnest/screenshots'),
  ]);

  final MethodChannel channel;

  @override
  Future<void> saveToPhotos(Uint8List png) async {
    try {
      VideoScreenshotLimits.png(png);
    } on VideoScreenshotFailure catch (error) {
      throw IosScreenshotFailure(error.message);
    }
    try {
      final saved = await channel.invokeMethod<bool>('saveToPhotos', png);
      if (saved != true) {
        throw const IosScreenshotFailure('未能保存到相册，请重试。');
      }
    } on PlatformException catch (error) {
      if (error.code == 'permission') {
        throw const IosScreenshotFailure('无法保存到相册，请在系统设置中允许 ReelNest 添加照片。');
      }
      throw const IosScreenshotFailure('未能保存到相册，请重试。');
    } on MissingPluginException {
      throw const IosScreenshotFailure('当前设备不支持保存到相册。');
    }
  }
}

class IosScreenshotFailure implements Exception {
  const IosScreenshotFailure(this.message);
  final String message;
  @override
  String toString() => message;
}
