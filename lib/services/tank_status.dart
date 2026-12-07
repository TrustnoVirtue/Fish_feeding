import '../models/cloud_models.dart';

/// Severity used by the dashboard, AI prompt and notifications.
enum StatusLevel { unknown, good, warning, critical }

class SensorStatus {
  const SensorStatus({
    required this.kind,
    required this.level,
    required this.label,
    required this.detail,
    this.reading,
    this.stale = false,
  });

  final SensorKind kind;
  final StatusLevel level;
  final String label;
  final String detail;
  final SensorReading? reading;
  final bool stale;

  bool get connected => reading != null;

  String get valueText {
    final r = reading;
    if (r == null) return 'N/A';
    final value = '${kind.format(r.value)}${kind.unit.isEmpty ? '' : ' ${kind.unit}'}';
    return stale ? '$value (stale)' : value;
  }
}

/// Snapshot of all three sensors at one point in time.
class TankStatus {
  const TankStatus({required this.sensors, required this.evaluatedAt});

  final List<SensorStatus> sensors;
  final DateTime evaluatedAt;

  SensorStatus sensor(SensorKind kind) =>
      sensors.firstWhere((s) => s.kind == kind);

  SensorStatus get temperature => sensor(SensorKind.temperature);
  SensorStatus get ph => sensor(SensorKind.ph);
  SensorStatus get turbidity => sensor(SensorKind.turbidity);

  bool get hasAnyReading => sensors.any((s) => s.connected);

  StatusLevel get level {
    if (!hasAnyReading) return StatusLevel.unknown;
    if (sensors.any((s) => s.level == StatusLevel.critical)) {
      return StatusLevel.critical;
    }
    if (sensors.any((s) => s.level == StatusLevel.warning)) {
      return StatusLevel.warning;
    }
    return StatusLevel.good;
  }

  String get headline => switch (level) {
        StatusLevel.critical => 'Tank needs attention',
        StatusLevel.warning => 'Check your tank',
        StatusLevel.good => 'Tank looks healthy',
        StatusLevel.unknown => 'No sensor data yet',
      };

  String get detail {
    if (!hasAnyReading) {
      return 'Connect the ESP32 or enable demo sensors in Settings.';
    }
    final problems = sensors
        .where((s) =>
            s.connected &&
            (s.level == StatusLevel.warning || s.level == StatusLevel.critical))
        .toList();
    if (problems.isNotEmpty) {
      return problems.map((s) => '${s.kind.label}: ${s.detail}').join(' ');
    }
    final connected = sensors.where((s) => s.connected).toList();
    final missing =
        sensors.where((s) => !s.connected).map((s) => s.kind.label).toList();
    final inRange = connected.map((s) => s.kind.label).join(', ');
    final base =
        '$inRange ${connected.length == 1 ? 'is' : 'are'} in range.';
    if (missing.isEmpty) return base;
    return '$base ${missing.join(' and ')} sensor${missing.length == 1 ? '' : 's'} not connected yet.';
  }

  /// Compact body for a notification.
  String get notificationBody {
    if (!hasAnyReading) return '';
    final parts = sensors
        .where((s) => s.connected)
        .map((s) => '${s.kind.label} ${s.valueText} - ${s.label}');
    final missing = sensors.where((s) => !s.connected).map((s) => s.kind.label);
    final buffer = StringBuffer(parts.join(' | '));
    if (missing.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write(' | ');
      buffer.write('${missing.join(', ')} not connected');
    }
    return buffer.toString();
  }

  /// Used to de-duplicate background notifications.
  String get signature => sensors
      .map((s) => '${s.kind.name}:${s.level.name}${s.stale ? ':stale' : ''}')
      .join('|');
}

/// Rule-based tank health. These are freshwater community defaults; tune the
/// constants (or make them user settings) for a specific species.
class TankStatusEvaluator {
  const TankStatusEvaluator._();

  static const double tempMin = 24.0;
  static const double tempMax = 28.0;
  static const double tempWarnMin = 22.0;
  static const double tempWarnMax = 30.0;

  static const double phMin = 6.5;
  static const double phMax = 7.5;
  static const double phWarnMin = 6.0;
  static const double phWarnMax = 8.0;

  static const double turbidityMax = 5.0;
  static const double turbidityWarnMax = 10.0;

  static const Duration staleAfter = Duration(minutes: 2);

  static String _rangeNumber(double value) =>
      value == value.roundToDouble()
          ? value.toStringAsFixed(0)
          : value.toStringAsFixed(1);

  static String targetRange(SensorKind kind) => switch (kind) {
        SensorKind.temperature =>
          '${_rangeNumber(tempMin)}-${_rangeNumber(tempMax)} °C',
        SensorKind.ph => '${_rangeNumber(phMin)}-${_rangeNumber(phMax)}',
        SensorKind.turbidity =>
          'clear < ${_rangeNumber(turbidityMax)} NTU',
      };

  static TankStatus evaluate({
    SensorReading? temperature,
    SensorReading? ph,
    SensorReading? turbidity,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return TankStatus(
      evaluatedAt: at,
      sensors: [
        _temperature(temperature, at),
        _ph(ph, at),
        _turbidity(turbidity, at),
      ],
    );
  }

  static bool _isStale(SensorReading reading, DateTime now) =>
      now.difference(reading.updatedAt) > staleAfter;

  static SensorStatus _invalid(
    SensorKind kind,
    SensorReading reading,
    bool stale,
  ) =>
      SensorStatus(
        kind: kind,
        level: StatusLevel.warning,
        label: 'Invalid reading',
        detail: 'The sensor reported a value that is not a number.',
        reading: reading,
        stale: stale,
      );

  static SensorStatus _temperature(SensorReading? r, DateTime now) {
    if (r == null) {
      return const SensorStatus(
        kind: SensorKind.temperature,
        level: StatusLevel.unknown,
        label: 'No reading',
        detail: 'Connect the ESP32 or enable demo sensors.',
      );
    }
    final stale = _isStale(r, now);
    final v = r.value;
    if (!v.isFinite) return _invalid(SensorKind.temperature, r, stale);
    late final StatusLevel level;
    late final String label;
    late final String detail;
    if (v < tempWarnMin || v > tempWarnMax) {
      level = StatusLevel.critical;
      label = v < tempWarnMin ? 'Too cold' : 'Too hot';
      detail = '${v.toStringAsFixed(1)} °C is outside the safe range.';
    } else if (v < tempMin || v > tempMax) {
      level = StatusLevel.warning;
      label = v < tempMin ? 'Cool' : 'Warm';
      detail = '${v.toStringAsFixed(1)} °C; comfort range is $tempMin-$tempMax °C.';
    } else {
      level = StatusLevel.good;
      label = 'Optimal';
      detail = '${v.toStringAsFixed(1)} °C within $tempMin-$tempMax °C.';
    }
    return SensorStatus(
      kind: SensorKind.temperature,
      level: stale && level == StatusLevel.good ? StatusLevel.warning : level,
      label: stale ? '$label - stale' : label,
      detail: stale ? 'Last update is over 2 minutes old.' : detail,
      reading: r,
      stale: stale,
    );
  }

  static SensorStatus _ph(SensorReading? r, DateTime now) {
    if (r == null) {
      return const SensorStatus(
        kind: SensorKind.ph,
        level: StatusLevel.unknown,
        label: 'Not connected',
        detail: 'Waiting for the pH sensor.',
      );
    }
    final stale = _isStale(r, now);
    final v = r.value;
    if (!v.isFinite) return _invalid(SensorKind.ph, r, stale);
    late final StatusLevel level;
    late final String label;
    late final String detail;
    if (v < phWarnMin || v > phWarnMax) {
      level = StatusLevel.critical;
      label = v < phWarnMin ? 'Too acidic' : 'Too alkaline';
      detail = 'pH ${v.toStringAsFixed(2)} is outside the safe range.';
    } else if (v < phMin || v > phMax) {
      level = StatusLevel.warning;
      label = v < phMin ? 'Slightly acidic' : 'Slightly alkaline';
      detail = 'pH ${v.toStringAsFixed(2)}; target is $phMin-$phMax.';
    } else {
      level = StatusLevel.good;
      label = 'Balanced';
      detail = 'pH ${v.toStringAsFixed(2)} within $phMin-$phMax.';
    }
    return SensorStatus(
      kind: SensorKind.ph,
      level: stale && level == StatusLevel.good ? StatusLevel.warning : level,
      label: stale ? '$label - stale' : label,
      detail: stale ? 'Last update is over 2 minutes old.' : detail,
      reading: r,
      stale: stale,
    );
  }

  static SensorStatus _turbidity(SensorReading? r, DateTime now) {
    if (r == null) {
      return const SensorStatus(
        kind: SensorKind.turbidity,
        level: StatusLevel.unknown,
        label: 'Not connected',
        detail: 'Waiting for the turbidity sensor.',
      );
    }
    final stale = _isStale(r, now);
    final v = r.value;
    if (!v.isFinite) return _invalid(SensorKind.turbidity, r, stale);
    late final StatusLevel level;
    late final String label;
    late final String detail;
    if (v > turbidityWarnMax) {
      level = StatusLevel.critical;
      label = 'Very cloudy';
      detail = '${v.toStringAsFixed(1)} NTU; water is very cloudy.';
    } else if (v > turbidityMax) {
      level = StatusLevel.warning;
      label = 'Cloudy';
      detail = '${v.toStringAsFixed(1)} NTU; target is under $turbidityMax NTU.';
    } else {
      level = StatusLevel.good;
      label = 'Clear';
      detail = '${v.toStringAsFixed(1)} NTU; water is clear.';
    }
    return SensorStatus(
      kind: SensorKind.turbidity,
      level: stale && level == StatusLevel.good ? StatusLevel.warning : level,
      label: stale ? '$label - stale' : label,
      detail: stale ? 'Last update is over 2 minutes old.' : detail,
      reading: r,
      stale: stale,
    );
  }
}
