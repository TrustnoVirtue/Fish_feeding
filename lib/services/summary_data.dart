import '../models/cloud_models.dart';
import 'rtdb_service.dart';
import 'summary_snapshot.dart';

/// Collects the live sensor data used by the AI orb and AI notifications.
class SummaryDataCollector {
  SummaryDataCollector({RtdbService? rtdb}) : _rtdb = rtdb ?? RtdbService();

  final RtdbService _rtdb;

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

    return SummarySnapshot.build(
      temperatures: temperatures,
      ph: ph,
      turbidity: turbidity,
      ratePerHour: RtdbService.ratePerHour(temperatures),
      now: DateTime.now(),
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
