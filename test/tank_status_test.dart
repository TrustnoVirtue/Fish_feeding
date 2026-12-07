import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/tank_status.dart';

void main() {
  final now = DateTime(2026, 1, 1, 12, 0);

  SensorReading reading(double value, {Duration age = const Duration(seconds: 10)}) =>
      SensorReading(value: value, updatedAt: now.subtract(age));

  group('TankStatusEvaluator', () {
    test('all sensors in range is healthy', () {
      final status = TankStatusEvaluator.evaluate(
        temperature: reading(26.5),
        ph: reading(7.1),
        turbidity: reading(3.0),
        now: now,
      );

      expect(status.level, StatusLevel.good);
      expect(status.headline, 'Tank looks healthy');
      expect(status.temperature.label, 'Optimal');
      expect(status.ph.label, 'Balanced');
      expect(status.turbidity.label, 'Clear');
    });

    test('temperature boundaries: good, warn, critical', () {
      for (final value in [24.0, 28.0]) {
        final status = TankStatusEvaluator.evaluate(
          temperature: reading(value),
          now: now,
        );
        expect(status.temperature.level, StatusLevel.good, reason: '$value');
      }
      for (final value in [22.0, 30.0, 23.0, 29.0]) {
        final status = TankStatusEvaluator.evaluate(
          temperature: reading(value),
          now: now,
        );
        expect(
          status.temperature.level,
          StatusLevel.warning,
          reason: '$value',
        );
      }
      for (final value in [21.9, 30.1, 18.0, 33.0]) {
        final status = TankStatusEvaluator.evaluate(
          temperature: reading(value),
          now: now,
        );
        expect(
          status.temperature.level,
          StatusLevel.critical,
          reason: '$value',
        );
      }
    });

    test('pH and turbidity levels', () {
      expect(
        TankStatusEvaluator.evaluate(ph: reading(6.2), now: now).ph.level,
        StatusLevel.warning,
      );
      expect(
        TankStatusEvaluator.evaluate(ph: reading(5.8), now: now).ph.level,
        StatusLevel.critical,
      );
      expect(
        TankStatusEvaluator.evaluate(turbidity: reading(7.5), now: now)
            .turbidity
            .level,
        StatusLevel.warning,
      );
      expect(
        TankStatusEvaluator.evaluate(turbidity: reading(12.0), now: now)
            .turbidity
            .level,
        StatusLevel.critical,
      );
    });

    test('stale reading is flagged and at least a warning', () {
      final status = TankStatusEvaluator.evaluate(
        temperature: reading(26.5, age: const Duration(minutes: 5)),
        now: now,
      );

      expect(status.temperature.stale, isTrue);
      expect(status.temperature.level, StatusLevel.warning);
      expect(status.level, StatusLevel.warning);
      expect(status.temperature.label, contains('stale'));
    });

    test('missing secondary sensors do not make a healthy tank unhealthy', () {
      final status = TankStatusEvaluator.evaluate(
        temperature: reading(26.5),
        now: now,
      );

      expect(status.level, StatusLevel.good);
      expect(status.ph.connected, isFalse);
      expect(status.turbidity.connected, isFalse);
      expect(status.detail, contains('not connected'));
    });

    test('no readings at all is unknown', () {
      final status = TankStatusEvaluator.evaluate(now: now);

      expect(status.level, StatusLevel.unknown);
      expect(status.headline, 'No sensor data yet');
      expect(status.notificationBody, isEmpty);
    });

    test('non-finite values are never healthy', () {
      final invalid = SensorReading(value: double.nan, updatedAt: now);
      final status = TankStatusEvaluator.evaluate(
        temperature: invalid,
        ph: invalid,
        turbidity: invalid,
        now: now,
      );

      expect(status.level, StatusLevel.warning);
      expect(status.temperature.label, 'Invalid reading');
      expect(status.ph.label, 'Invalid reading');
      expect(status.turbidity.label, 'Invalid reading');
    });

    test('signature changes with status but not with tiny value changes', () {
      final good = TankStatusEvaluator.evaluate(
        temperature: reading(26.0),
        ph: reading(7.0),
        turbidity: reading(2.0),
        now: now,
      );
      final sameLevel = TankStatusEvaluator.evaluate(
        temperature: reading(27.0),
        ph: reading(7.2),
        turbidity: reading(3.0),
        now: now,
      );
      final bad = TankStatusEvaluator.evaluate(
        temperature: reading(29.5),
        ph: reading(7.0),
        turbidity: reading(2.0),
        now: now,
      );

      expect(sameLevel.signature, good.signature);
      expect(bad.signature, isNot(good.signature));
    });

    test('target ranges are documented consistently', () {
      expect(TankStatusEvaluator.targetRange(SensorKind.temperature), '24-28 °C');
      expect(TankStatusEvaluator.targetRange(SensorKind.ph), '6.5-7.5');
      expect(
        TankStatusEvaluator.targetRange(SensorKind.turbidity),
        'clear < 5 NTU',
      );
    });
  });
}
