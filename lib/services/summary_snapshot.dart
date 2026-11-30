import '../models/cloud_models.dart';
import '../models/feed_log.dart';
import '../models/feeding_schedule.dart';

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
    required this.staleTemperatureCount,
    required this.feedCount,
    required this.normalFeeds,
    required this.reducedFeeds,
    required this.skippedFeeds,
    required this.lastFedAt,
    required this.feedSources,
    required this.scheduleCount,
    required this.scheduleTimes,
    required this.alertCount,
    required this.alertsByType,
    required this.unseenAlerts,
    required this.temperatureSamples,
    required this.feedSamples,
    required this.alertSamples,
  });

  static const int maxTemperatureSamples = 12;
  static const int maxFeedSamples = 20;
  static const int maxAlertSamples = 15;
  static const int maxScheduleTimes = 12;

  final DateTime generatedAt;
  final int temperatureCount;
  final DateTime? firstTemperatureAt;
  final DateTime? lastTemperatureAt;
  final double? minTempC;
  final double? maxTempC;
  final double? avgTempC;
  final double? latestTempC;
  final double? ratePerHour;
  final int staleTemperatureCount;
  final int feedCount;
  final int normalFeeds;
  final int reducedFeeds;
  final int skippedFeeds;
  final DateTime? lastFedAt;
  final Map<String, int> feedSources;
  final int scheduleCount;
  final List<String> scheduleTimes;
  final int alertCount;
  final Map<String, int> alertsByType;
  final int unseenAlerts;
  final List<TemperatureReading> temperatureSamples;
  final List<CloudFeedLog> feedSamples;
  final List<AlertItem> alertSamples;

  static SummarySnapshot build({
    required List<TemperatureReading> temperatures,
    required List<CloudFeedLog> feeds,
    required List<CloudSchedule> schedules,
    required List<AlertItem> alerts,
    double? ratePerHour,
    DateTime? now,
  }) {
    final generated = now ?? DateTime.now();
    final temps = [...temperatures]
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    final values = temps.map((t) => t.valueC).toList();
    final sortedFeeds = [...feeds]
      ..sort((a, b) => b.fedAt.compareTo(a.fedAt));
    final sortedAlerts = [...alerts]
      ..sort((a, b) => b.at.compareTo(a.at));
    final times = schedules
        .map((s) =>
            '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}')
        .toList()
      ..sort();

    final sources = <String, int>{};
    var normal = 0;
    var reduced = 0;
    var skipped = 0;
    for (final feed in sortedFeeds) {
      sources[feed.source] = (sources[feed.source] ?? 0) + 1;
      if (feed.portion <= 0) {
        skipped++;
      } else if (feed.portion < 0.99) {
        reduced++;
      } else {
        normal++;
      }
    }

    final alertTypes = <String, int>{};
    var unseen = 0;
    for (final alert in sortedAlerts) {
      alertTypes[alert.type] = (alertTypes[alert.type] ?? 0) + 1;
      if (!alert.seen) unseen++;
    }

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
      latestTempC: temps.isEmpty ? null : temps.last.valueC,
      ratePerHour: ratePerHour,
      staleTemperatureCount: temps.where((t) => t.isStale).length,
      feedCount: sortedFeeds.length,
      normalFeeds: normal,
      reducedFeeds: reduced,
      skippedFeeds: skipped,
      lastFedAt: sortedFeeds.isEmpty ? null : sortedFeeds.first.fedAt,
      feedSources: Map<String, int>.unmodifiable(sources),
      scheduleCount: schedules.length,
      scheduleTimes: _sample(times, maxScheduleTimes),
      alertCount: sortedAlerts.length,
      alertsByType: Map<String, int>.unmodifiable(alertTypes),
      unseenAlerts: unseen,
      temperatureSamples: _sample(temps, maxTemperatureSamples),
      feedSamples: _sample(sortedFeeds, maxFeedSamples),
      alertSamples: _sample(sortedAlerts, maxAlertSamples),
    );
  }

  String toPrompt() {
    final buffer = StringBuffer()
      ..writeln('Summarize this aquarium telemetry for an IoT thesis demo.')
      ..writeln(
        'Use ONLY the numbers below. Never invent values; write N/A when missing.',
      )
      ..writeln(
        'Write four short labelled sections: Overview, Temperature, Feeding, '
        'Alerts & advice. Keep the whole answer under 180 words.',
      )
      ..writeln()
      ..writeln('COVERAGE')
      ..writeln('Generated: ${_time(generatedAt)}')
      ..writeln(
        'Temperature window: ${_time(firstTemperatureAt)} to '
        '${_time(lastTemperatureAt)}',
      )
      ..writeln('Temperature readings: $temperatureCount (stale: $staleTemperatureCount)')
      ..writeln('Min / avg / max C: ${_temp(minTempC)} / ${_temp(avgTempC)} / ${_temp(maxTempC)}')
      ..writeln('Latest C: ${_temp(latestTempC)}  Change per hour: ${_rate(ratePerHour)}')
      ..writeln('Feed events: $feedCount (normal $normalFeeds, reduced $reducedFeeds, skipped $skippedFeeds)')
      ..writeln('Last feed: ${_time(lastFedAt)}')
      ..writeln('Feed sources: ${_counts(feedSources)}')
      ..writeln('Schedules: $scheduleCount at ${scheduleTimes.join(', ')}')
      ..writeln('Alerts: $alertCount (unseen $unseenAlerts) ${_counts(alertsByType)}');

    if (temperatureSamples.isNotEmpty) {
      buffer..writeln()..writeln('TEMPERATURE SAMPLES (oldest to newest)');
      for (final t in temperatureSamples) {
        buffer.writeln('${_temp(t.valueC)} C at ${_time(t.updatedAt)}');
      }
    }
    if (feedSamples.isNotEmpty) {
      buffer..writeln()..writeln('FEED LOG SAMPLES (newest first)');
      for (final f in feedSamples) {
        buffer.writeln(
          '${_time(f.fedAt)} source=${f.source} portion=${(f.portion * 100).round()}%',
        );
      }
    }
    if (alertSamples.isNotEmpty) {
      buffer..writeln()..writeln('ALERT SAMPLES (newest first)');
      for (final a in alertSamples) {
        final message = a.message.length > 80
            ? '${a.message.substring(0, 80)}...'
            : a.message;
        buffer.writeln('${_time(a.at)} ${a.type}: $message');
      }
    }
    return buffer.toString();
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

  static String _counts(Map<String, int> counts) {
    if (counts.isEmpty) return 'none';
    final entries = counts.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries.map((e) => '${e.key}=${e.value}').join(', ');
  }
}

CloudFeedLog feedLogFromLocal(FeedLog log) => CloudFeedLog(
      fedAt: log.fedAt,
      source: log.source,
      portion: log.portion,
    );

CloudSchedule scheduleFromLocal(FeedingSchedule schedule, DateTime now) =>
    CloudSchedule(
      hour: schedule.time.hour,
      minute: schedule.time.minute,
      portion: 1.0,
      enabled: true,
      createdBy: 'app',
      createdAt: now,
    );
