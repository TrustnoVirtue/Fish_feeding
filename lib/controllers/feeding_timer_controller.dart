import 'dart:async';

import 'package:flutter/material.dart';

import '../models/feed_log.dart';
import '../models/feeding_schedule.dart';
import '../repositories/feeding_repository.dart';

/// Controls feeding schedules. Firebase RTDB is source of truth;
/// local SQLite ([FeedingRepository]) is the offline mirror.
class FeedingTimerController {
  FeedingTimerController({FeedingRepository? repository})
      : _repository = repository ?? FeedingRepository();

  Timer? _timer;
  bool _watching = false;
  String? _lastFiredMinuteKey;
  final List<FeedingSchedule> _schedules = <FeedingSchedule>[];
  final List<FeedLog> _recentLogs = <FeedLog>[];
  final FeedingRepository _repository;

  bool get isWatching => _watching;
  List<FeedingSchedule> get schedules =>
      List<FeedingSchedule>.unmodifiable(_schedules);
  List<FeedLog> get recentLogs => List<FeedLog>.unmodifiable(_recentLogs);

  Future<void> initialize() async {
    _schedules
      ..clear()
      ..addAll(await _repository.getSchedules());
    await refreshLogs();
  }

  /// Watches schedules once per 30s. Dedupes per minute so a matching
  /// schedule fires exactly once (fixes double-feed in the same minute).
  void startScheduleWatcher(
    Future<void> Function(FeedingSchedule schedule, String message)
        onScheduleMatch,
  ) {
    stopWatcher();
    _watching = true;

    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = TimeOfDay.now();
      final minuteKey =
          '${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day} ${now.hour}:${now.minute}';
      if (_lastFiredMinuteKey == minuteKey) return;
      for (final schedule in _schedules) {
        if (schedule.matches(now)) {
          _lastFiredMinuteKey = minuteKey;
          unawaited(onScheduleMatch(schedule, 'Scheduled Feeding Time!'));
          break;
        }
      }
    });
  }

  void stopWatcher() {
    _timer?.cancel();
    _timer = null;
    _watching = false;
  }

  Future<FeedingSchedule> addSchedule(TimeOfDay time) async {
    final schedule = await _repository.addSchedule(time);
    _schedules.add(schedule);
    return schedule;
  }

  /// Schedule-only (no fake feed-log row — keeps lastFedAt accurate).
  Future<FeedingSchedule> addScheduleWithHistory({
    required TimeOfDay time,
    required String historyEntry,
  }) async {
    final schedule = await _repository.addSchedule(time);
    _schedules.add(schedule);
    await refreshLogs();
    return schedule;
  }

  Future<void> attachCloudKey(FeedingSchedule schedule, String cloudKey) async {
    final id = schedule.id;
    if (id == null) return;
    await _repository.updateScheduleCloudKey(id, cloudKey);
    final index = _schedules.indexWhere((s) => s.id == id);
    if (index >= 0) {
      _schedules[index] = _schedules[index].copyWith(cloudKey: cloudKey);
    }
  }

  Future<void> removeScheduleAt(int index) async {
    final schedule = _schedules[index];
    if (schedule.id != null) {
      await _repository.deleteSchedule(schedule.id!);
    }
    _schedules.removeAt(index);
  }

  Future<void> clearSchedules() async {
    await _repository.clearSchedules();
    _schedules.clear();
  }

  Future<void> recordFeedEvent(String source, {double portion = 1.0}) async {
    await _repository.recordFeedEvent(source: source, portion: portion);
    await refreshLogs();
  }

  Future<void> refreshLogs() async {
    _recentLogs
      ..clear()
      ..addAll(await _repository.getRecentFeedLogs());
  }

  void dispose() {
    stopWatcher();
  }
}
