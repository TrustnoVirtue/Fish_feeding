import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/camera_service.dart';
import 'package:thesis_app_fish/services/summary_snapshot.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12, 0);

  List<SensorReading> temperatures(int count) => List.generate(
        count,
        (i) => SensorReading(
          value: 24.0 + i * 0.1,
          updatedAt: now.subtract(Duration(minutes: count - i)),
        ),
      );

  group('SummarySnapshot', () {
    test('aggregates temperature history and caps raw samples', () {
      final snapshot = SummarySnapshot.build(
        temperatures: temperatures(30),
        ph: SensorReading(value: 7.1, updatedAt: now),
        turbidity: SensorReading(value: 2.5, updatedAt: now),
        ratePerHour: 1.5,
        now: now,
      );

      expect(snapshot.generatedAt, now);
      expect(snapshot.temperatureCount, 30);
      expect(snapshot.minTempC, 24.0);
      expect(snapshot.maxTempC, 26.9);
      expect(snapshot.avgTempC, closeTo(25.45, 0.001));
      expect(snapshot.latestTempC, 26.9);
      expect(snapshot.ratePerHour, 1.5);
      expect(snapshot.firstTemperatureAt, isNotNull);
      expect(snapshot.lastTemperatureAt, isNotNull);
      expect(
        snapshot.lastTemperatureAt!.isAfter(snapshot.firstTemperatureAt!),
        isTrue,
      );
      expect(
        snapshot.temperatureSamples.length,
        SummarySnapshot.maxTemperatureSamples,
      );
      expect(snapshot.temperatureSamples.first.value, 24.0);
      expect(snapshot.temperatureSamples.last.value, 26.9);
      expect(snapshot.status.level.name, 'good');
    });

    test('handles empty data without inventing values', () {
      final snapshot = SummarySnapshot.build(
        temperatures: const [],
        now: now,
      );

      expect(snapshot.temperatureCount, 0);
      expect(snapshot.minTempC, isNull);
      expect(snapshot.avgTempC, isNull);
      expect(snapshot.latestTempC, isNull);
      expect(snapshot.ph, isNull);
      expect(snapshot.turbidity, isNull);

      final prompt = snapshot.toPrompt();
      expect(prompt, contains('Temperature readings: 0'));
      expect(prompt, contains('Min / avg / max C: N/A / N/A / N/A'));
      expect(prompt, contains('pH: N/A'));
      expect(prompt, contains('Turbidity: N/A'));
      expect(prompt, contains('Overall: No sensor data yet'));
      expect(prompt, isNot(contains('TEMPERATURE SAMPLES')));
    });

    test('prompt includes pH, turbidity, targets and no-invention rule', () {
      final prompt = SummarySnapshot.build(
        temperatures: temperatures(5),
        ph: SensorReading(value: 7.2, updatedAt: now),
        turbidity: SensorReading(value: 3.5, updatedAt: now),
        now: now,
      ).toPrompt();

      expect(prompt, contains('Use ONLY the numbers below'));
      expect(prompt, contains('Overview, Temperature, pH, Turbidity'));
      expect(prompt, contains('pH: 7.20'));
      expect(prompt, contains('target 6.5-7.5'));
      expect(prompt, contains('Turbidity: 3.5 NTU'));
      expect(prompt, contains('clear < 5 NTU'));
      expect(prompt, contains('Overall: Tank looks healthy'));
      expect(prompt, contains('TEMPERATURE SAMPLES'));
    });

    test('prompt includes camera indicators without claiming vision', () {
      final prompt = SummarySnapshot.build(
        temperatures: temperatures(3),
        ph: SensorReading(value: 7.0, updatedAt: now),
        turbidity: SensorReading(value: 2.0, updatedAt: now),
        camera: CameraFeatures(
          width: 640,
          height: 480,
          meanBrightness: 90,
          contrast: 20,
          sharpness: 5,
          redMean: 100,
          greenMean: 120,
          blueMean: 95,
          capturedAt: now,
        ),
        now: now,
      ).toPrompt();

      expect(prompt, contains('CAMERA (visual indicators, NOT object recognition)'));
      expect(prompt, contains('Camera frame 640x480'));
      expect(prompt, contains('brightness 90/255'));
      expect(prompt, contains('Never claim to see fish'));
    });

    test('prompt admits camera failure without speculating', () {
      final prompt = SummarySnapshot.build(
        temperatures: temperatures(3),
        cameraError: 'timed out',
        now: now,
      ).toPrompt();

      expect(prompt, contains('CAMERA: unavailable (timed out)'));
      expect(prompt, contains('Do not speculate'));
    });

    test('marks a stale latest temperature honestly', () {
      final snapshot = SummarySnapshot.build(
        temperatures: [
          SensorReading(
            value: 26.0,
            updatedAt: now.subtract(const Duration(minutes: 5)),
          ),
        ],
        now: now,
      );

      expect(snapshot.status.temperature.stale, isTrue);
      expect(snapshot.toPrompt(), contains('Stale: yes'));
    });
  });
}
