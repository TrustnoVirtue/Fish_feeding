import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'camera_access.dart';

class CameraKeyStore {
  CameraKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _cameraKey = 'aquasmart_camera_key';

  final FlutterSecureStorage _storage;

  Future<String?> read() async {
    final value = (await _storage.read(key: _cameraKey))?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<void> write(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await clear();
      return;
    }
    await _storage.write(key: _cameraKey, value: trimmed);
  }

  Future<String> replace() async {
    final key = createCameraKey();
    await write(key);
    return key;
  }

  Future<void> clear() => _storage.delete(key: _cameraKey);
}
