import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/local_database.dart';
import '../models/dashboard_models.dart';
import '../models/feed_log.dart';
import '../models/feeding_schedule.dart';

class FeedingRepository {
  FeedingRepository({LocalDatabase? database})
      : _database = database ?? LocalDatabase.instance;

  final LocalDatabase _database;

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

  Future<FeedingSchedule> addScheduleWithHistory({
    required TimeOfDay time,
    required String source,
  }) async {
    final db = await _database.database;

    return db.transaction((txn) async {
      final scheduleId = await txn.insert(
        'feeding_schedules',
        FeedingSchedule(time: time).toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await txn.insert(
        'feed_logs',
        FeedLog(
          fedAt: DateTime.now(),
          source: source,
        ).toMap()
          ..remove('id'),
      );

      return FeedingSchedule(id: scheduleId, time: time);
    });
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

  Future<void> recordFeedEvent({required String source}) async {
    final db = await _database.database;
    await db.insert(
      'feed_logs',
      FeedLog(
        fedAt: DateTime.now(),
        source: source,
      ).toMap()
        ..remove('id'),
    );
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
