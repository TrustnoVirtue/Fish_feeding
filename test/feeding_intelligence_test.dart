import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/feeding_intelligence.dart';

void main() {
  group('FeedingIntelligence', () {
    test('optimal temp gives normal portion', () {
      final d = FeedingIntelligence.evaluate(26.5);
      expect(d.shouldFeed, isTrue);
      expect(d.portion, 1.0);
      expect(d.level, FeedingLevel.normal);
      expect(d.alertType, isNull);
    });

    test('edge optimal bounds are normal', () {
      expect(FeedingIntelligence.evaluate(24.0).level, FeedingLevel.normal);
      expect(FeedingIntelligence.evaluate(28.0).level, FeedingLevel.normal);
    });

    test('suboptimal temp gives reduced portion', () {
      final cold = FeedingIntelligence.evaluate(23.0);
      expect(cold.shouldFeed, isTrue);
      expect(cold.portion, 0.6);
      expect(cold.level, FeedingLevel.reduced);
      expect(cold.alertType, isNotNull);

      final warm = FeedingIntelligence.evaluate(29.0);
      expect(warm.portion, 0.6);
      expect(warm.level, FeedingLevel.reduced);
    });

    test('stress temp skips feeding + alert', () {
      final cold = FeedingIntelligence.evaluate(21.0);
      expect(cold.shouldFeed, isFalse);
      expect(cold.portion, 0.0);
      expect(cold.level, FeedingLevel.skip);
      expect(cold.alertType, 'temp_low');

      final hot = FeedingIntelligence.evaluate(31.0);
      expect(hot.shouldFeed, isFalse);
      expect(hot.alertType, 'temp_high');
    });

    test('critical temp skips', () {
      expect(FeedingIntelligence.evaluate(18.0).shouldFeed, isFalse);
      expect(FeedingIntelligence.evaluate(33.0).shouldFeed, isFalse);
    });

    test('null temp defaults to normal (fail-open)', () {
      final d = FeedingIntelligence.evaluate(null);
      expect(d.shouldFeed, isTrue);
      expect(d.portion, 1.0);
    });

    test('rapid change holds feeding', () {
      final d = FeedingIntelligence.evaluate(26.5, deltaPerHour: 2.5);
      expect(d.shouldFeed, isFalse);
      expect(d.alertType, 'temp_unstable');
    });
  });

  group('TemperatureReading', () {
    test('parses RTDB map with millis', () {
      final r = TemperatureReading.fromMap({
        'value': 27.3,
        'updatedAt': DateTime(2026, 1, 1).millisecondsSinceEpoch,
      });
      expect(r, isNotNull);
      expect(r!.valueC, 27.3);
      expect(r.updatedAt.year, 2026);
    });

    test('rejects invalid data instead of NaN/now', () {
      expect(TemperatureReading.fromMap({'value': 'bad'}), isNull);
      expect(
        TemperatureReading.fromMap({'value': 25.0}),
        isNull,
      );
      expect(
        AlertItem.fromEntry('k1', {'message': '', 'at': 123}),
        isNull,
      );
    });

    test('CloudSchedule round-trips millis', () {
      final now = DateTime.now();
      final s = CloudSchedule(
        hour: 7,
        minute: 30,
        portion: 0.6,
        enabled: true,
        createdBy: 'app',
        createdAt: now,
      );
      final map = s.toMap();
      expect(map['createdAt'], isA<int>());
      final back = CloudSchedule.fromMap(
        Map<dynamic, dynamic>.from(map),
      );
      expect(back, isNotNull);
      expect(back!.hour, 7);
      expect(back.portion, 0.6);
    });

    test('CloudFeedLog uses millis fedAt (accepts legacy ISO)', () {
      final now = DateTime.now();
      final log = CloudFeedLog(fedAt: now, source: 'manual', portion: 1.0);
      expect(log.toMap()['fedAt'], isA<int>());
      final legacy = CloudFeedLog.fromMap({
        'fedAt': now.toIso8601String(),
        'source': 'schedule',
        'portion': 0.6,
      });
      expect(legacy, isNotNull);
      expect(legacy!.portion, 0.6);
    });

    test('stale detection', () {
      final old = TemperatureReading(
        valueC: 25.0,
        updatedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      expect(old.isStale, isTrue);

      final fresh = TemperatureReading(
        valueC: 25.0,
        updatedAt: DateTime.now(),
      );
      expect(fresh.isStale, isFalse);
    });
  });
}
