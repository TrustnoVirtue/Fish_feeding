import 'package:shared_preferences/shared_preferences.dart';

/// Small persisted settings shared by the UI, notification timer and
/// background worker.
class AppPreferences {
  const AppPreferences._();

  static const String _aiIntervalKey = 'ai_summary_interval_minutes';
  static const String _backgroundAlertsKey = 'background_tank_alerts';
  static const String _lastBackgroundStateKey = 'background_last_state';
  static const String _lastBackgroundNotifiedKey =
      'background_last_notified_at';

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
}
