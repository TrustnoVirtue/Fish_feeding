import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/summary_snapshot.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12, 0);

  List<TemperatureReading> temperatures(int count) => List.generate(
        count,
        (i) => TemperatureReading(
          valueC: 24.0 + i * 0.1,
          updatedAt: now.subtract(Duration(minutes: (count - i) * 2)),
        ),
      );

  List<CloudFeedLog> feeds(int count) => List.generate(
        count,
        (i) => CloudFeedLog(
          fedAt: now.subtract(Duration(hours: count - i)),
          source: i.isEven ? 'manual' : 'schedule',
          portion: i % 3 == 0 ? 0.0 : (i % 3 == 1 ? 0.6 : 1.0),
        ),
      );

  List<AlertItem> alerts(int count) => List.generate(
        count,
        (i) => AlertItem(
          key: 'k$i',
          type: i.isEven ? 'temp_low_warn' : 'temp_unstable',
          message: 'Alert number $i',
          at: now.subtract(Duration(minutes: count - i)),
          seen: i.isEven,
        ),
      );

  List<CloudSchedule> schedules() => [
        CloudSchedule(
          hour: 7,
          minute: 30,
          portion: 1.0,
          enabled: true,
          createdBy: 'app',
          createdAt: now,
        ),
        CloudSchedule(
          hour: 19,
          minute: 0,
          portion: 0.6,
          enabled: true,
          createdBy: 'ml',
          createdAt: now,
        ),
      ];

  group('SummarySnapshot', () {
    test('aggregates the full history and caps raw samples', () {
      final snapshot = SummarySnapshot.build(
        temperatures: temperatures(30),
        feeds: feeds(30),
        schedules: schedules(),
        alerts: alerts(20),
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

      expect(snapshot.feedCount, 30);
      expect(snapshot.skippedFeeds, 10);
      expect(snapshot.reducedFeeds, 10);
      expect(snapshot.normalFeeds, 10);
      expect(snapshot.feedSources['manual'], 15);
      expect(snapshot.feedSources['schedule'], 15);

      expect(snapshot.scheduleCount, 2);
      expect(snapshot.scheduleTimes, ['07:30', '19:00']);
      expect(snapshot.alertCount, 20);
      expect(snapshot.alertsByType['temp_low_warn'], 10);
      expect(snapshot.alertsByType['temp_unstable'], 10);
      expect(snapshot.unseenAlerts, 10);

      expect(
        snapshot.temperatureSamples.length,
        SummarySnapshot.maxTemperatureSamples,
      );
      expect(snapshot.feedSamples.length, SummarySnapshot.maxFeedSamples);
      expect(snapshot.alertSamples.length, SummarySnapshot.maxAlertSamples);
      expect(snapshot.temperatureSamples.first.valueC, 24.0);
      expect(snapshot.temperatureSamples.last.valueC, 26.9);
      expect(snapshot.feedSamples.first.fedAt.isAfter(snapshot.feedSamples.last.fedAt), isTrue);
    });

    test('handles empty data without inventing values', () {
      final snapshot = SummarySnapshot.build(
        temperatures: const [],
        feeds: const [],
        schedules: const [],
        alerts: const [],
        now: now,
      );

      expect(snapshot.temperatureCount, 0);
      expect(snapshot.minTempC, isNull);
      expect(snapshot.avgTempC, isNull);
      expect(snapshot.lastFedAt, isNull);
      expect(snapshot.scheduleTimes, isEmpty);

      final prompt = snapshot.toPrompt();
      expect(prompt, contains('Temperature readings: 0'));
      expect(prompt, contains('Min / avg / max C: N/A / N/A / N/A'));
      expect(prompt, contains('Last feed: N/A'));
      expect(prompt, isNot(contains('TEMPERATURE SAMPLES')));
    });

    test('prompt includes bounded samples and explicit no-invention rule', () {
      final prompt = SummarySnapshot.build(
        temperatures: temperatures(30),
        feeds: feeds(30),
        schedules: schedules(),
        alerts: alerts(20),
        now: now,
      ).toPrompt();

      expect(prompt, contains('Use ONLY the numbers below'));
      expect(prompt, contains('COVERAGE'));
      expect(prompt, contains('TEMPERATURE SAMPLES'));
      expect(prompt, contains('FEED LOG SAMPLES'));
      expect(prompt, contains('ALERT SAMPLES'));
      expect(prompt, contains('Schedules: 2 at 07:30, 19:00'));
      expect(prompt, contains('portion=0%'));
    });
  });
}
