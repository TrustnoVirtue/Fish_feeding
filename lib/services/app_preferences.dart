import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'camera_analysis.dart';

/// Small persisted settings shared by the UI, notification timer and
/// background worker.
class AppPreferences {
  const AppPreferences._();

  static const String _aiIntervalKey = 'ai_summary_interval_minutes';
  static const String _backgroundAlertsKey = 'background_tank_alerts';
  static const String _lastBackgroundStateKey = 'background_last_state';
  static const String _lastBackgroundNotifiedKey =
      'background_last_notified_at';
  static const String _lastCameraFeaturesKey = 'last_camera_features';
  static const String _aiProviderKey = 'ai_provider';
  static const String _geminiModelKey = 'gemini_model';
  static const String _permissionOnboardingKey = 'permissions_onboarding_seen';

  static const String defaultGeminiModel = 'gemini-3.5-flash-lite';

  static Future<bool> permissionOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_permissionOnboardingKey) ?? false;
  }

  static Future<void> setPermissionOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_permissionOnboardingKey, true);
  }

  static Future<String> aiProvider() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_aiProviderKey) ?? 'qwen';
  }

  static Future<void> setAiProvider(String provider) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_aiProviderKey, provider);
  }

  static Future<String> geminiModel() async {
    final prefs = await SharedPreferences.getInstance();
    final model = prefs.getString(_geminiModelKey)?.trim() ?? '';
    return model.isEmpty ? defaultGeminiModel : model;
  }

  static Future<void> setGeminiModel(String model) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = model.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_geminiModelKey);
    } else {
      await prefs.setString(_geminiModelKey, trimmed);
    }
  }

  static Future<int> aiIntervalMinutes() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_aiIntervalKey) ?? 0;
  }

  static Future<void> setAiIntervalMinutes(int minutes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_aiIntervalKey, minutes);
  }

  static Future<bool> backgroundAlertsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_backgroundAlertsKey) ?? false;
  }

  static Future<void> setBackgroundAlertsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_backgroundAlertsKey, enabled);
  }

  static Future<String?> lastBackgroundState() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastBackgroundStateKey);
  }

  static Future<void> setLastBackgroundState(String state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackgroundStateKey, state);
  }

  static Future<int?> lastBackgroundNotifiedAt() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_lastBackgroundNotifiedKey);
  }

  static Future<void> setLastBackgroundNotifiedAt(DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _lastBackgroundNotifiedKey,
      at.millisecondsSinceEpoch,
    );
  }

  static Future<void> resetBackgroundState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastBackgroundStateKey);
    await prefs.remove(_lastBackgroundNotifiedKey);
  }

  static Future<CameraFeatures?> lastCameraFeatures() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastCameraFeaturesKey);
    if (raw == null) return null;
    try {
      return CameraFeatures.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static Future<void> setLastCameraFeatures(CameraFeatures features) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastCameraFeaturesKey,
      jsonEncode(features.toJson()),
    );
  }
}
