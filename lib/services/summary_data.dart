import '../models/cloud_models.dart';
import '../repositories/feeding_repository.dart';
import 'rtdb_service.dart';
import 'summary_snapshot.dart';

class SummaryDataCollector {
  SummaryDataCollector({RtdbService? rtdb, FeedingRepository? repository})
      : _rtdb = rtdb ?? RtdbService(),
        _repository = repository ?? FeedingRepository();

  final RtdbService _rtdb;
  final FeedingRepository _repository;

  Future<SummarySnapshot> collect(String uid) async {
    final now = DateTime.now();
    List<TemperatureReading> temperatures;
    try {
      temperatures = await _rtdb.recentTemperatures(uid, limit: 500);
    } catch (_) {
      temperatures = <TemperatureReading>[];
    }
    final feeds = await _feeds(uid);
    final schedules = await _schedules(uid, now);
    final alerts = await _alerts(uid);

    return SummarySnapshot.build(
      temperatures: temperatures,
      feeds: feeds,
      schedules: schedules,
      alerts: alerts,
      ratePerHour: RtdbService.ratePerHour(temperatures),
      now: now,
    );
  }

  Future<List<CloudFeedLog>> _feeds(String uid) async {
    try {
      final cloud = await _rtdb.recentFeedLogs(uid, limit: 300);
      if (cloud.isNotEmpty) return cloud;
    } catch (_) {}
    try {
      return (await _repository.getRecentFeedLogs(limit: 200))
          .map(feedLogFromLocal)
          .toList();
    } catch (_) {
      return <CloudFeedLog>[];
    }
  }

  Future<List<CloudSchedule>> _schedules(String uid, DateTime now) async {
    try {
      final cloud = await _rtdb.recentSchedules(uid);
      if (cloud.isNotEmpty) return cloud;
    } catch (_) {}
    try {
      return (await _repository.getSchedules())
          .map((s) => scheduleFromLocal(s, now))
          .toList();
    } catch (_) {
      return <CloudSchedule>[];
    }
  }

  Future<List<AlertItem>> _alerts(String uid) async {
    try {
      return await _rtdb.recentAlerts(uid, limit: 100);
    } catch (_) {
      return <AlertItem>[];
    }
  }
}
