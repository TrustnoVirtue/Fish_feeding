import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'camera_access.dart';

class CameraKeyStore {
  CameraKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _cameraKey = 'aquasmart_camera_key';
  static const String _relayKey = 'aquasmart_camera_relay';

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

  Future<CameraRelay> readRelay() async {
    try {
      final raw = await _storage.read(key: _relayKey);
      if (raw == null || raw.trim().isEmpty) return const CameraRelay();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const CameraRelay();
      return CameraRelay.fromJson(decoded);
    } catch (_) {
      return const CameraRelay();
    }
  }

  Future<void> writeRelay(CameraRelay relay) async {
    if (!relay.isConfigured) {
      await _storage.delete(key: _relayKey);
      return;
    }
    await _storage.write(
      key: _relayKey,
      value: jsonEncode(relay.toJson()),
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: _cameraKey);
    await _storage.delete(key: _relayKey);
  }
}
