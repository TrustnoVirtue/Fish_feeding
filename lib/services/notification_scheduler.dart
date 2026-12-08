import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_preferences.dart';
import 'ai_summary_service.dart';
import 'notification_service.dart';
import 'summary_data.dart';

/// Foreground AI summary notifications.
///
/// A Dart timer only runs while the app process is alive, so the settings copy
/// says summaries require the app to be open. Background safety alerts are
/// handled separately by WorkManager.
class NotificationScheduler with WidgetsBindingObserver {
  NotificationScheduler({required this.uid});

  final String uid;

  Timer? _timer;
  int _intervalMinutes = 0;
  bool _generating = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    await refresh();
  }

  /// Re-reads the interval from settings and restarts the timer.
  Future<void> refresh() async {
    _intervalMinutes = await AppPreferences.aiIntervalMinutes();
    _timer?.cancel();
    _timer = null;
    if (_intervalMinutes <= 0) return;
    _timer = Timer.periodic(
      Duration(minutes: _intervalMinutes),
      (_) => _tick(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
  }

  Future<void> _tick() async {
    if (_generating || _lifecycle != AppLifecycleState.resumed) return;
    _generating = true;
    final ai = AiSummaryService();
    try {
      final readiness = await ai.checkReadiness();
      if (readiness.readiness != AiReadiness.ready) return;

      final snapshot = await SummaryDataCollector().collect(uid);
      final result = await ai.summarize(snapshot.toPrompt());
      if (result.text.isEmpty) return;
      await NotificationService.instance.showAiSummary(
        title: 'AquaSmart - ${snapshot.status.headline}',
        summary: result.text,
      );
    } catch (error) {
      debugPrint('AI summary notification failed: $error');
    } finally {
      ai.dispose();
      _generating = false;
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }
}
