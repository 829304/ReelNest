import '../../../domain/media_source.dart';
import '../../../platform/secure_credential_store.dart';
import '../../../storage/credential_store.dart';

class RatingsSettingsRepository {
  RatingsSettingsRepository({CredentialStore? store})
    : store =
          store ??
          SecureCredentialStore(
            key: 'io.github.user829304.reelnest.mdblist.api-key',
          );

  final CredentialStore store;

  Future<String> credential() async {
    try {
      return (await store.read() ?? '').trim();
    } catch (_) {
      throw const SourceFailure('无法读取评分服务 Key，请重试。');
    }
  }

  Future<void> saveCredential(String raw) async {
    final value = raw.trim();
    if (value.length > 4096 || value.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw const SourceFailure('MDBList API Key 格式不正确。');
    }
    try {
      if (value.isEmpty) {
        await store.clear();
      } else {
        await store.write(value);
      }
    } catch (_) {
      throw const SourceFailure('评分服务 Key 保存失败，请重试。');
    }
  }

  Future<void> clearCredential() => saveCredential('');
}
