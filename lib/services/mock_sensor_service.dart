import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/cloud_models.dart';
import 'rtdb_service.dart';

/// Simulated ESP32 feed until hardware is wired.
///
/// Writes temperature, pH and turbidity to Firebase every [interval].
/// Toggle from Settings; keep OFF once the real ESP32 is live.
class MockSensorService {
  MockSensorService({RtdbService? rtdb, Random? random})
      : _rtdbOverride = rtdb,
        _random = random ?? Random();

  static final MockSensorService instance = MockSensorService();

  RtdbService? _rtdbOverride;
  RtdbService get _rtdb => _rtdbOverride ??= RtdbService();
  final Random _random;
  final ValueNotifier<bool> running = ValueNotifier<bool>(false);
  Timer? _timer;
  double _temperature = 26.5;
  double _ph = 7.1;
  double _turbidity = 3.0;

  bool get isRunning => _timer?.isActive ?? false;

  void start(String uid, {Duration interval = const Duration(seconds: 15)}) {
    stop();
    running.value = true;
    unawaited(_tick(uid));
    _timer = Timer.periodic(interval, (_) => _tick(uid));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    running.value = false;
  }

  Future<void> _tick(String uid) async {
    _temperature += (_random.nextDouble() - 0.5) * 0.8;
    if (_random.nextDouble() < 0.05) {
      _temperature += _random.nextBool() ? 2.0 : -2.0;
    }
    _temperature = _temperature.clamp(23.0, 31.0);

    _ph += (_random.nextDouble() - 0.5) * 0.12;
    if (_random.nextDouble() < 0.03) {
      _ph += _random.nextBool() ? 0.5 : -0.5;
    }
    _ph = _ph.clamp(5.8, 8.4);

    _turbidity += (_random.nextDouble() - 0.5) * 0.8;
    if (_random.nextDouble() < 0.05) _turbidity += 3.0;
    _turbidity = _turbidity.clamp(0.5, 14.0);

    try {
      await Future.wait([
        _rtdb.pushSensor(
          uid: uid,
          kind: SensorKind.temperature,
          value: double.parse(_temperature.toStringAsFixed(1)),
        ),
        _rtdb.pushSensor(
          uid: uid,
          kind: SensorKind.ph,
          value: double.parse(_ph.toStringAsFixed(2)),
        ),
        _rtdb.pushSensor(
          uid: uid,
          kind: SensorKind.turbidity,
          value: double.parse(_turbidity.toStringAsFixed(1)),
        ),
      ]);
    } catch (_) {
      // Ignore transient network errors; next tick retries.
    }
  }
}
