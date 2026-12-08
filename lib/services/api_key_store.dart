import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps provider credentials out of SharedPreferences and source control.
abstract class ApiKeyStore {
  Future<String?> readGeminiKey();

  Future<void> writeGeminiKey(String key);

  Future<void> deleteGeminiKey();
}

class SecureApiKeyStore implements ApiKeyStore {
  SecureApiKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _geminiKey = 'gemini_api_key';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readGeminiKey() async {
    final value = (await _storage.read(key: _geminiKey))?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  @override
  Future<void> writeGeminiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await deleteGeminiKey();
      return;
    }
    await _storage.write(key: _geminiKey, value: trimmed);
  }

  @override
  Future<void> deleteGeminiKey() => _storage.delete(key: _geminiKey);
}
