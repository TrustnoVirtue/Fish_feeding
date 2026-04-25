import 'dart:async';

import 'package:flutter/material.dart';

import '../models/feed_log.dart';
import '../models/feeding_schedule.dart';
import '../repositories/feeding_repository.dart';

class FeedingTimerController {
  FeedingTimerController({FeedingRepository? repository})
      : _repository = repository ?? FeedingRepository();

  int _selectedMinutes = 1;
  int _remainingSeconds = 0;
  bool _isRunning = false;
  Timer? _timer;
  final List<FeedingSchedule> _schedules = <FeedingSchedule>[];
  final List<FeedLog> _recentLogs = <FeedLog>[];
  final FeedingRepository _repository;

  int get selectedMinutes => _selectedMinutes;
  int get remainingSeconds => _remainingSeconds;
  bool get isRunning => _isRunning;
  List<FeedingSchedule> get schedules =>
      List<FeedingSchedule>.unmodifiable(_schedules);
  List<FeedLog> get recentLogs => List<FeedLog>.unmodifiable(_recentLogs);

  Future<void> initialize() async {
    _schedules
      ..clear()
      ..addAll(await _repository.getSchedules());
    await refreshLogs();
  }

  void setIntervalMinutes(int minutes) {
    _selectedMinutes = minutes;
  }

  void startIntervalTimer(
    VoidCallback onTick,
    Future<void> Function(String message) onFinished,
  ) {
    stopTimer();
    _isRunning = true;
    _remainingSeconds = _selectedMinutes * 60;

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remainingSeconds > 0) {
        _remainingSeconds--;
        onTick();
        return;
      }

      stopTimer();
      onTick();
      unawaited(onFinished('Feeding Time!'));
    });
  }

  void startScheduleWatcher(
    Future<void> Function(FeedingSchedule schedule, String message)
        onScheduleMatch,
  ) {
    stopTimer();
    _isRunning = true;

    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = TimeOfDay.now();
      for (final schedule in _schedules) {
        if (schedule.matches(now)) {
          unawaited(onScheduleMatch(schedule, 'Scheduled Feeding Time!'));
          break;
        }
      }
    });
  }

  Future<void> addSchedule(TimeOfDay time) async {
    final schedule = await _repository.addSchedule(time);
    _schedules.add(schedule);
  }

  Future<void> addScheduleWithHistory({
    required TimeOfDay time,
    required String historyEntry,
  }) async {
    final schedule = await _repository.addScheduleWithHistory(
      time: time,
      source: historyEntry,
    );
    _schedules.add(schedule);
    await refreshLogs();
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

  Future<void> recordFeedEvent(String source) async {
    await _repository.recordFeedEvent(source: source);
    await refreshLogs();
  }

  Future<void> refreshLogs() async {
    _recentLogs
      ..clear()
      ..addAll(await _repository.getRecentFeedLogs());
  }

  String formatRemainingTime() {
    final minutes = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void stopTimer() {
    _timer?.cancel();
    _timer = null;
    _isRunning = false;
  }

  void dispose() {
    stopTimer();
  }
}
