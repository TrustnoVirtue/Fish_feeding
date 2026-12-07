import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../models/cloud_models.dart';
import 'app_preferences.dart';
import 'notification_service.dart';
import 'rtdb_service.dart';
import 'tank_status.dart';

const String tankAlertTask = 'aquasmart.tankAlerts';

/// Entry point for the periodic background tank check.
///
/// Runs without the UI. It only evaluates safety thresholds; AI inference is
/// deliberately left to the foreground because the local model is too heavy
/// for a short background slice.
@pragma('vm:entry-point')
void backgroundCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();

    if (task != tankAlertTask) return true;

    try {
      await Firebase.initializeApp();
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        // Never create a fresh anonymous account here: it would point at a
        // different tank. The foreground app establishes the owner.
        debugPrint('Tank alert check skipped: no signed-in user.');
        return true;
      }

      final rtdb = RtdbService();
      final now = DateTime.now();
      SensorReading? temperature;
      SensorReading? ph;
      SensorReading? turbidity;
      try {
        temperature =
            await rtdb.currentSensor(user.uid, SensorKind.temperature);
      } catch (_) {}
      try {
        ph = await rtdb.currentSensor(user.uid, SensorKind.ph);
      } catch (_) {}
      try {
        turbidity =
            await rtdb.currentSensor(user.uid, SensorKind.turbidity);
      } catch (_) {}

      final status = TankStatusEvaluator.evaluate(
        temperature: temperature,
        ph: ph,
        turbidity: turbidity,
        now: now,
      );

      final previous = await AppPreferences.lastBackgroundState();
      if (status.level == StatusLevel.good ||
          status.level == StatusLevel.unknown) {
        await AppPreferences.setLastBackgroundState(status.signature);
        return true;
      }
      if (previous == status.signature) return true;

      final notifications = NotificationService.instance;
      await notifications.ensureInitialized();
      await notifications.showTankAlert(
        title: status.headline,
        body: status.notificationBody.isNotEmpty
            ? status.notificationBody
            : status.detail,
      );
      await AppPreferences.setLastBackgroundState(status.signature);
      await AppPreferences.setLastBackgroundNotifiedAt(now);
      return true;
    } catch (error, stack) {
      debugPrint('Tank alert check failed: $error\n$stack');
      return true;
    }
  });
}

/// Registers or cancels the periodic background check.
class BackgroundAlerts {
  const BackgroundAlerts._();

  static const Duration frequency = Duration(minutes: 15);

  static Future<void> sync(bool enabled) async {
    if (enabled) {
      await Workmanager().registerPeriodicTask(
        tankAlertTask,
        tankAlertTask,
        frequency: frequency,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        backoffPolicy: BackoffPolicy.linear,
        backoffPolicyDelay: const Duration(minutes: 5),
      );
    } else {
      await Workmanager().cancelByUniqueName(tankAlertTask);
    }
  }
}
