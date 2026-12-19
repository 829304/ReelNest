import 'package:flutter/services.dart';

abstract interface class ShareTextService {
  Future<void> share({required String text, String? subject});
}

/// Presents the native iOS share sheet for plain text through a method channel.
class PlatformShareTextService implements ShareTextService {
  const PlatformShareTextService([
    this.channel = const MethodChannel('reelnest/share'),
  ]);

  final MethodChannel channel;

  @override
  Future<void> share({required String text, String? subject}) =>
      channel.invokeMethod<void>('shareText', {
        'text': text,
        'subject': ?subject,
      });
}
