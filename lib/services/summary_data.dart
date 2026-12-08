import 'dart:async';

import '../models/cloud_models.dart';
import 'app_preferences.dart';
import 'camera_service.dart';
import 'rtdb_service.dart';
import 'summary_snapshot.dart';

/// Collects the live sensor and camera data used by the AI orb/notifications.
class SummaryDataCollector {
  SummaryDataCollector({RtdbService? rtdb, CameraService? camera})
      : _rtdb = rtdb ?? RtdbService(),
        _camera = camera;

  final RtdbService _rtdb;
  final CameraService? _camera;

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

    CameraFeatures? camera;
    String? cameraError;
    final cameraUrl = await _cameraUrl();
    if (cameraUrl.isNotEmpty) {
      final service = _camera ?? CameraService();
      try {
        final snapshot = await service.fetch(
          cameraUrl,
          timeout: const Duration(seconds: 4),
        );
        camera = snapshot.features;
      } catch (error) {
        cameraError = _cameraError(error);
      } finally {
        if (_camera == null) service.dispose();
      }
    }

    return SummarySnapshot.build(
      temperatures: temperatures,
      ph: ph,
      turbidity: turbidity,
      ratePerHour: RtdbService.ratePerHour(temperatures),
      now: DateTime.now(),
      camera: camera,
      cameraError: cameraError,
    );
  }

  Future<String> _cameraUrl() async {
    try {
      return await AppPreferences.cameraUrl();
    } catch (_) {
      return '';
    }
  }

  String _cameraError(Object error) {
    if (error is TimeoutException) return 'timed out';
    if (error is CameraException) return error.message;
    return 'could not reach the camera';
  }

  Future<T?> _read<T>(Future<T> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }
}
