import '../../application/source_providers.dart';

/// Adds iOS-specific troubleshooting guidance for local-network connection
/// failures without changing the shared connector error messages.
String iosNetworkGuidance(String message) {
  if (!message.contains('无法连接服务器') && !message.contains('连接超时')) {
    return message;
  }
  return '$message\n若连接局域网服务器，请确认系统“设置 > 隐私与安全性 > 本地网络”已允许 ReelNest 访问。';
}

String iosSourceErrorMessage(Object error) =>
    iosNetworkGuidance(sourceErrorMessage(error));
