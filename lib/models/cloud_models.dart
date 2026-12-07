/// Cloud models mirroring the RTDB schema (see rtdb_schema.dart).
/// Single tank per user. RTDB timestamps are millis-epoch INT.
library;

/// Water sensors the app displays.
enum SensorKind {
  temperature('temperature', 'Temperature', '°C', 1),
  ph('pH', 'pH', '', 2),
  turbidity('turbidity', 'Turbidity', 'NTU', 1);

  const SensorKind(this.pathSegment, this.label, this.unit, this.decimals);

  /// Exact RTDB key under `sensors/` (pH keeps its capital H).
  final String pathSegment;
  final String label;
  final String unit;
  final int decimals;

  String format(double value) => value.toStringAsFixed(decimals);
}

/// One `{value, updatedAt}` reading from `sensors/{kind}/current`.
class SensorReading {
  const SensorReading({required this.value, required this.updatedAt});

  final double value;
  final DateTime updatedAt;

  /// Returns null on invalid data instead of NaN/fake timestamps.
  static SensorReading? fromMap(Map<dynamic, dynamic> map) {
    final rawValue = map['value'];
    double? value;
    if (rawValue is num) {
      value = rawValue.toDouble();
    } else {
      value = double.tryParse('$rawValue');
    }
    if (value == null || value.isNaN || value.isInfinite) return null;

    final rawTs = map['updatedAt'] ?? map['at'];
    DateTime? ts;
    if (rawTs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawTs.toInt());
    } else if (rawTs is String) {
      ts = DateTime.tryParse(rawTs);
    }
    if (ts == null) return null;
    return SensorReading(value: value, updatedAt: ts);
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'value': value,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  bool get isStale =>
      DateTime.now().difference(updatedAt) > const Duration(minutes: 2);
}

class AlertItem {
  const AlertItem({
    required this.key,
    required this.type,
    required this.message,
    required this.at,
    required this.seen,
  });

  final String key;
  final String type;
  final String message;
  final DateTime at;
  final bool seen;

  /// Returns null when required fields are missing/invalid.
  static AlertItem? fromEntry(String key, Map<dynamic, dynamic> map) {
    final rawAt = map['at'];
    DateTime? at;
    if (rawAt is num) {
      at = DateTime.fromMillisecondsSinceEpoch(rawAt.toInt());
    } else if (rawAt is String) {
      at = DateTime.tryParse(rawAt);
    }
    if (at == null) return null;
    final message = '${map['message'] ?? ''}';
    if (message.isEmpty) return null;
    return AlertItem(
      key: key,
      type: '${map['type'] ?? 'info'}',
      message: message,
      at: at,
      seen: map['seen'] == true,
    );
  }
}

/// Typed schedule row (`feeder/schedules/{pushId}`).
/// Retained for the ESP32 feeder contract; the app UI is sensors-only.
class CloudSchedule {
  const CloudSchedule({
    required this.hour,
    required this.minute,
    required this.portion,
    required this.enabled,
    required this.createdBy,
    required this.createdAt,
  });

  final int hour;
  final int minute;
  final double portion;
  final bool enabled;
  final String createdBy;
  final DateTime createdAt;

  static CloudSchedule? fromMap(Map<dynamic, dynamic> map) {
    final hour = map['hour'];
    final minute = map['minute'];
    if (hour is! num || minute is! num) return null;
    final rawPortion = map['portion'];
    final portion = rawPortion is num
        ? rawPortion.toDouble()
        : double.tryParse('$rawPortion');
    if (portion == null || portion.isNaN) return null;
    final rawTs = map['createdAt'];
    DateTime? ts;
    if (rawTs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawTs.toInt());
    } else if (rawTs is String) {
      // Backward compat: early builds used ISO strings.
      ts = DateTime.tryParse(rawTs);
    }
    if (ts == null) return null;
    return CloudSchedule(
      hour: hour.toInt(),
      minute: minute.toInt(),
      portion: portion,
      enabled: map['enabled'] != false,
      createdBy: '${map['createdBy'] ?? 'app'}',
      createdAt: ts,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'hour': hour,
        'minute': minute,
        'portion': portion,
        'enabled': enabled,
        'createdBy': createdBy,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };
}

/// Typed feed-log row (`feeder/logs/{pushId}`).
/// `fedAt` is millis-epoch INT (frozen). Accepts legacy ISO strings on read.
class CloudFeedLog {
  const CloudFeedLog({
    required this.fedAt,
    required this.source,
    required this.portion,
  });

  final DateTime fedAt;
  final String source;
  final double portion;

  static CloudFeedLog? fromMap(Map<dynamic, dynamic> map) {
    final rawTs = map['fedAt'];
    DateTime? ts;
    if (rawTs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawTs.toInt());
    } else if (rawTs is String) {
      ts = DateTime.tryParse(rawTs);
    }
    if (ts == null) return null;
    final rawPortion = map['portion'];
    final portion = rawPortion is num
        ? rawPortion.toDouble()
        : double.tryParse('$rawPortion') ?? 1.0;
    if (portion.isNaN) return null;
    final source = '${map['source'] ?? 'manual'}';
    if (source.isEmpty) return null;
    return CloudFeedLog(fedAt: ts, source: source, portion: portion);
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'fedAt': fedAt.millisecondsSinceEpoch,
        'source': source,
        'portion': portion,
      };
}
