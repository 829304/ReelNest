import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget tests have no Swift plugin. Model the grant lifecycle only; actual
/// path checks and filesystem operations still run in the application.
void useTransientAccessFixture() {
  if (!Platform.isMacOS) return;
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('reelnest/transient_file_access');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final active = <String>{};
  var next = 0;
  setUp(() {
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      switch (call.method) {
        case 'acquire':
          final path = args['path'] as String;
          if (path.isEmpty) throw PlatformException(code: 'invalid_argument');
          final token = 'scope-${next++}';
          active.add(token);
          return {
            'token': token,
            'bookmark': Uint8List.fromList([1]),
          };
        case 'release':
          expect(active.remove(args['token']), isTrue);
          return null;
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    expect(active, isEmpty);
  });
}
