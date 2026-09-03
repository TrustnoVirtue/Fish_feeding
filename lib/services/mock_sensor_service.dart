import 'dart:async';
import 'dart:math';

import 'rtdb_service.dart';

/// Simulated ESP32 temperature feed until hardware is wired.
///
/// Writes a realistic random-walk around 26.5C every [interval] to
/// `users/{uid}/sensors/temperature/...` via [RtdbService].
/// Toggle from UI; keep OFF once the real ESP32 is live.
class MockSensorService {
  MockSensorService({RtdbService? rtdb, Random? random})
      : _rtdb = rtdb ?? RtdbService(),
        _random = random ?? Random();

  final RtdbService _rtdb;
  final Random _random;
  Timer? _timer;
  double _current = 26.5;

  bool get isRunning => _timer?.isActive ?? false;

  void start(
    String uid, {
    Duration interval = const Duration(seconds: 15),
  }) {
    stop();
    // Immediate first write so UI isn't empty.
    unawaited(_tick(uid));
    _timer = Timer.periodic(interval, (_) => _tick(uid));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick(String uid) async {
    // Random walk +/-0.4C, clamped 23-31; 5% chance of spike for alert demo.
    _current += (_random.nextDouble() - 0.5) * 0.8;
    if (_random.nextDouble() < 0.05) {
      _current += _random.nextBool() ? 2.0 : -2.0;
    }
    _current = _current.clamp(23.0, 31.0);
    final rounded = double.parse(_current.toStringAsFixed(1));
    try {
      await _rtdb.pushTemperature(uid: uid, valueC: rounded);
    } catch (_) {
      // Ignore transient network errors; next tick retries.
    }
  }
}
