import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/local_database.dart';
import '../models/dashboard_models.dart';
import '../models/feed_log.dart';
import '../models/feeding_schedule.dart';

/// Local SQLite mirror. Firebase RTDB is source of truth; this repo is the
/// offline cache. Feed logs are capped to avoid unbounded growth.
class FeedingRepository {
  FeedingRepository({LocalDatabase? database})
      : _database = database ?? LocalDatabase.instance;

  final LocalDatabase _database;

  static const int maxFeedLogs = 200;

  Future<List<FeedingSchedule>> getSchedules() async {
    final db = await _database.database;
    final results = await db.query(
      'feeding_schedules',
      orderBy: 'hour ASC, minute ASC',
    );

    return results.map(FeedingSchedule.fromMap).toList();
  }

  Future<FeedingSchedule> addSchedule(TimeOfDay time) async {
    final db = await _database.database;
    final schedule = FeedingSchedule(time: time);
    final id = await db.insert(
      'feeding_schedules',
      schedule.toMap()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    return FeedingSchedule(id: id, time: time);
  }

  /// Legacy: previously also wrote a feed_logs row on schedule-create,
  /// which polluted lastFedAt/dashboard. Now schedule-only (no history).
  Future<FeedingSchedule> addScheduleWithHistory({
    required TimeOfDay time,
    required String source,
  }) async {
    return addSchedule(time);
  }

  Future<void> updateScheduleCloudKey(int id, String cloudKey) async {
    final db = await _database.database;
    await db.update(
      'feeding_schedules',
      <String, Object?>{'cloud_key': cloudKey},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> deleteSchedule(int id) async {
    final db = await _database.database;
    await db.delete(
      'feeding_schedules',
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> clearSchedules() async {
    final db = await _database.database;
    await db.delete('feeding_schedules');
  }

  Future<void> recordFeedEvent({
    required String source,
    double portion = 1.0,
  }) async {
    final db = await _database.database;
    await db.insert(
      'feed_logs',
      FeedLog(
        fedAt: DateTime.now(),
        source: source,
        portion: portion,
      ).toMap()
        ..remove('id'),
    );
    await pruneFeedLogs();
  }

  Future<void> pruneFeedLogs() async {
    final db = await _database.database;
    await db.execute('''
      DELETE FROM feed_logs WHERE id NOT IN (
        SELECT id FROM feed_logs ORDER BY id DESC LIMIT $maxFeedLogs
      )
    ''');
  }

  Future<List<FeedLog>> getRecentFeedLogs({int limit = 5}) async {
    final db = await _database.database;
    final results = await db.query(
      'feed_logs',
      orderBy: 'id DESC',
      limit: limit,
    );

    return results.map(FeedLog.fromMap).toList();
  }

  Future<FeedingDashboardData> getDashboardData() async {
    final schedules = await getSchedules();
    final logs = await getRecentFeedLogs(limit: 1);

    return FeedingDashboardData(
      scheduleCount: schedules.length,
      lastFedAt: logs.isEmpty ? null : logs.first.fedAt,
    );
  }
}
