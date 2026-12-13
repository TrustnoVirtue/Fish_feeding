import '../models/cloud_models.dart';
import 'app_preferences.dart';
import 'camera_analysis.dart';
import 'rtdb_service.dart';
import 'summary_snapshot.dart';

/// Collects the live sensor and last photo data used by the AI orb/notifications.
class SummaryDataCollector {
  SummaryDataCollector({
    RtdbService? rtdb,
    Future<CameraFeatures?> Function()? lastCameraFeatures,
  })  : _rtdb = rtdb ?? RtdbService(),
        _lastCameraFeatures =
            lastCameraFeatures ?? AppPreferences.lastCameraFeatures;

  final RtdbService _rtdb;
  final Future<CameraFeatures?> Function() _lastCameraFeatures;

  Future<SummarySnapshot> collect(String uid) async {
    final history = await _read(
          () => _rtdb.recentTemperatures(uid, limit: 500),
        ) ??
        const <SensorReading>[];
    final currentTemp = await _read(
      () => _rtdb.currentSensor(uid, SensorKind.temperature),
    );
    final ph = await _read(
      () => _rtdb.currentSensor(uid, SensorKind.ph),
    );
    final turbidity = await _read(
      () => _rtdb.currentSensor(uid, SensorKind.turbidity),
    );

    final temperatures = [...history];
    if (currentTemp != null &&
        (temperatures.isEmpty ||
            currentTemp.updatedAt.isAfter(temperatures.last.updatedAt))) {
      temperatures.add(currentTemp);
    }

    final camera = await _read(_lastCameraFeatures);

    return SummarySnapshot.build(
      temperatures: temperatures,
      ph: ph,
      turbidity: turbidity,
      ratePerHour: RtdbService.ratePerHour(temperatures),
      now: DateTime.now(),
      camera: camera,
    );
  }

  Future<T?> _read<T>(Future<T> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }
}
