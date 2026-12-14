import '../models/cloud_models.dart';
import '../models/fish_analysis.dart';
import 'tank_status.dart';

/// Sensor and last-camera-analysis snapshot fed to the AI model.
class SummarySnapshot {
  const SummarySnapshot({
    required this.generatedAt,
    required this.temperatureCount,
    required this.firstTemperatureAt,
    required this.lastTemperatureAt,
    required this.minTempC,
    required this.maxTempC,
    required this.avgTempC,
    required this.latestTempC,
    required this.ratePerHour,
    required this.ph,
    required this.turbidity,
    required this.status,
    required this.temperatureSamples,
    this.fishAnalysis,
  });

  static const int maxTemperatureSamples = 12;

  final DateTime generatedAt;
  final int temperatureCount;
  final DateTime? firstTemperatureAt;
  final DateTime? lastTemperatureAt;
  final double? minTempC;
  final double? maxTempC;
  final double? avgTempC;
  final double? latestTempC;
  final double? ratePerHour;
  final SensorReading? ph;
  final SensorReading? turbidity;
  final TankStatus status;
  final List<SensorReading> temperatureSamples;
  final FishAnalysis? fishAnalysis;

  static SummarySnapshot build({
    required List<SensorReading> temperatures,
    SensorReading? ph,
    SensorReading? turbidity,
    double? ratePerHour,
    DateTime? now,
    FishAnalysis? fishAnalysis,
  }) {
    final generated = now ?? DateTime.now();
    final temps = [...temperatures]
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    final values = temps.map((t) => t.value).toList();
    final latest = temps.isEmpty ? null : temps.last;
    final status = TankStatusEvaluator.evaluate(
      temperature: latest,
      ph: ph,
      turbidity: turbidity,
      now: generated,
    );

    return SummarySnapshot(
      generatedAt: generated,
      temperatureCount: temps.length,
      firstTemperatureAt: temps.isEmpty ? null : temps.first.updatedAt,
      lastTemperatureAt: temps.isEmpty ? null : temps.last.updatedAt,
      minTempC: values.isEmpty ? null : values.reduce((a, b) => a < b ? a : b),
      maxTempC: values.isEmpty ? null : values.reduce((a, b) => a > b ? a : b),
      avgTempC: values.isEmpty
          ? null
          : values.reduce((a, b) => a + b) / values.length,
      latestTempC: latest?.value,
      ratePerHour: ratePerHour,
      ph: ph,
      turbidity: turbidity,
      status: status,
      temperatureSamples: _sample(temps, maxTemperatureSamples),
      fishAnalysis: fishAnalysis,
    );
  }

  String toPrompt() {
    final buffer = StringBuffer()
      ..writeln('Summarize this aquarium telemetry for an IoT thesis demo.')
      ..writeln(
        'Use ONLY the numbers below. Never invent values; write N/A when a '
        'sensor is missing or stale.',
      )
      ..writeln(
        'Write short labelled sections: Overview, Temperature, pH, Turbidity, '
        'Recommended actions. If a last fish analysis is present, mention it '
        'briefly in Overview. Keep the whole answer under 180 words.',
      )
      ..writeln()
      ..writeln('COVERAGE')
      ..writeln('Generated: ${_time(generatedAt)}')
      ..writeln(
        'Temperature window: ${_time(firstTemperatureAt)} to '
        '${_time(lastTemperatureAt)}',
      )
      ..writeln('Temperature readings: $temperatureCount')
      ..writeln(
        'Min / avg / max C: ${_temp(minTempC)} / ${_temp(avgTempC)} / '
        '${_temp(maxTempC)}',
      )
      ..writeln(
        'Latest C: ${_temp(latestTempC)}  Change per hour: '
        '${_rate(ratePerHour)}  Stale: ${status.temperature.stale ? 'yes' : 'no'}',
      )
      ..writeln(
        'pH: ${_sensor(ph, SensorKind.ph)} (target '
        '${TankStatusEvaluator.targetRange(SensorKind.ph)}) - '
        '${status.ph.label}',
      )
      ..writeln(
        'Turbidity: ${_sensor(turbidity, SensorKind.turbidity)} (target '
        '${TankStatusEvaluator.targetRange(SensorKind.turbidity)}) - '
        '${status.turbidity.label}',
      )
      ..writeln('Overall: ${status.headline} - ${status.detail}');

    final fish = fishAnalysis;
    if (fish != null) {
      final age = generatedAt.difference(fish.analyzedAt);
      buffer
        ..writeln()
        ..writeln('LAST FISH ANALYSIS (from the phone camera, not live)')
        ..writeln(
          'Analyzed: ${_time(fish.analyzedAt)} (${_age(age)}). '
          'Model: ${fish.model.isEmpty ? 'N/A' : fish.model}',
        )
        ..writeln(fish.text)
        ..writeln(
          'Use this only as camera context. Do not claim to see the fish '
          'live. If the analysis is old, say it may be outdated.',
        );
    }

    if (temperatureSamples.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('TEMPERATURE SAMPLES (oldest to newest)');
      for (final t in temperatureSamples) {
        buffer.writeln(
          '${t.value.toStringAsFixed(1)} C at ${_time(t.updatedAt)}',
        );
      }
    }
    return buffer.toString();
  }

  String _sensor(SensorReading? reading, SensorKind kind) {
    if (reading == null) return 'N/A';
    final stale = generatedAt.difference(reading.updatedAt) >
        TankStatusEvaluator.staleAfter;
    final value =
        '${kind.format(reading.value)}${kind.unit.isEmpty ? '' : ' ${kind.unit}'}';
    return '$value at ${_time(reading.updatedAt)}${stale ? ' (STALE)' : ''}';
  }

  static List<T> _sample<T>(List<T> source, int limit) {
    if (source.length <= limit) return List<T>.unmodifiable(source);
    final out = <T>[];
    for (var i = 0; i < limit; i++) {
      final index = ((i * (source.length - 1)) / (limit - 1)).round();
      out.add(source[index]);
    }
    return List<T>.unmodifiable(out);
  }

  static String _time(DateTime? value) {
    if (value == null) return 'N/A';
    final m = value.month.toString().padLeft(2, '0');
    final d = value.day.toString().padLeft(2, '0');
    final h = value.hour.toString().padLeft(2, '0');
    final min = value.minute.toString().padLeft(2, '0');
    return '$m-$d $h:$min';
  }

  static String _temp(double? value) =>
      value == null ? 'N/A' : value.toStringAsFixed(1);

  static String _rate(double? value) =>
      value == null ? 'N/A' : '${value.toStringAsFixed(2)} C/hr';

  static String _age(Duration age) {
    if (age.isNegative) return 'just now';
    if (age.inMinutes < 1) return '${age.inSeconds}s ago';
    if (age.inHours < 1) return '${age.inMinutes}m ago';
    if (age.inDays < 1) return '${age.inHours}h ago';
    return '${age.inDays}d ago';
  }
}
