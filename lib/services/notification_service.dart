import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local notifications for tank alerts and AI summaries.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const String alertChannelId = 'tank_alerts';
  static const String aiChannelId = 'ai_summaries';
  static const String _alertChannelName = 'Tank alerts';
  static const String _aiChannelName = 'AI tank summaries';
  static const String _alertChannelDescription =
      'Warnings when temperature, pH or turbidity leave the safe range.';
  static const String _aiChannelDescription =
      'On-device AI summaries at the interval you choose.';

  static const int _aiNotificationId = 1001;
  static const int _alertNotificationId = 1002;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  Future<void>? _initializing;

  Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initializing ??= _initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initialize() async {
    const android = AndroidInitializationSettings('ic_stat_aqua');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings: settings);

    final androidPlugin = _android;
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        alertChannelId,
        _alertChannelName,
        description: _alertChannelDescription,
        importance: Importance.high,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        aiChannelId,
        _aiChannelName,
        description: _aiChannelDescription,
        importance: Importance.defaultImportance,
      ),
    );
    _initialized = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// Returns true when notifications are allowed, without prompting.
  Future<bool> notificationsEnabled() async {
    await ensureInitialized();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  /// Returns true when notifications are allowed.
  Future<bool> requestPermission() async {
    await ensureInitialized();
    final android = _android;
    final granted = await android?.requestNotificationsPermission();
    if (granted != null) return granted;
    return await android?.areNotificationsEnabled() ?? false;
  }

  Future<void> showTankAlert({
    required String title,
    required String body,
  }) async {
    await ensureInitialized();
    await _plugin.show(
      id: _alertNotificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          alertChannelId,
          _alertChannelName,
          channelDescription: _alertChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_aqua',
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  Future<void> showAiSummary({
    required String title,
    required String summary,
  }) async {
    await ensureInitialized();
    await _plugin.show(
      id: _aiNotificationId,
      title: title,
      body: summary,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          aiChannelId,
          _aiChannelName,
          channelDescription: _aiChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          icon: 'ic_stat_aqua',
          styleInformation: BigTextStyleInformation(summary),
        ),
      ),
    );
  }
}
