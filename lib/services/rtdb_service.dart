import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import '../models/cloud_models.dart';

class RtdbPaths {
  const RtdbPaths._();

  static String _owner(String uid) {
    if (uid.isEmpty ||
        uid.contains('/') ||
        uid.contains('\\') ||
        uid.contains('..')) {
      throw ArgumentError.value(uid, 'uid', 'Invalid Firebase Auth UID');
    }
    return 'users/$uid';
  }

  static String user(String uid) => _owner(uid);

  static String temperatureCurrent(String uid) =>
      '${_owner(uid)}/sensors/temperature/current';

  static String temperatureHistory(String uid) =>
      '${_owner(uid)}/sensors/temperature/history';

  static String schedules(String uid) => '${_owner(uid)}/feeder/schedules';

  static String logs(String uid) => '${_owner(uid)}/feeder/logs';

  static String command(String uid) => '${_owner(uid)}/feeder/command';

  static String alerts(String uid) => '${_owner(uid)}/alerts';
}

/// Central access to Firebase Realtime Database for AquaSmart.
///
/// Android-only thesis build. Firebase RTDB is the SOURCE OF TRUTH;
/// local SQLite is an offline mirror. All data is per-user:
/// `users/{uid}/...` so Auth rules (`auth != null`) isolate owners.
/// ESP32 uses the same paths (see README ESP32 contract).
class RtdbService {
  RtdbService({FirebaseDatabase? database})
      : _db =
            database ??
            FirebaseDatabase.instanceFor(
              app: FirebaseDatabase.instance.app,
              databaseURL:
                  'https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app',
            );

  final FirebaseDatabase _db;

  DatabaseReference tempCurrent(String uid) =>
      _db.ref(RtdbPaths.temperatureCurrent(uid));
  DatabaseReference tempHistory(String uid) =>
      _db.ref(RtdbPaths.temperatureHistory(uid));
  DatabaseReference schedules(String uid) =>
      _db.ref(RtdbPaths.schedules(uid));
  DatabaseReference logs(String uid) => _db.ref(RtdbPaths.logs(uid));
  DatabaseReference command(String uid) => _db.ref(RtdbPaths.command(uid));
  DatabaseReference alerts(String uid) => _db.ref(RtdbPaths.alerts(uid));

  // ---------- Streams ----------

  Stream<TemperatureReading?> temperatureStream(String uid) {
    return tempCurrent(uid).onValue.map((event) {
      final v = event.snapshot.value;
      if (v is Map) {
        return TemperatureReading.fromMap(
          Map<dynamic, dynamic>.from(v),
        );
      }
      return null;
    });
  }

  Stream<List<AlertItem>> alertsStream(String uid, {int limit = 20}) {
    return alerts(uid).limitToLast(limit).onValue.map((event) {
      final v = event.snapshot.value;
      if (v is! Map) return <AlertItem>[];
      final items = <AlertItem>[];
      v.forEach((key, value) {
        if (value is Map) {
          final item = AlertItem.fromEntry(
            '$key',
            Map<dynamic, dynamic>.from(value),
          );
          if (item != null) items.add(item);
        }
      });
      items.sort((a, b) => b.at.compareTo(a.at));
      return items;
    });
  }

  Stream<int> unseenAlertCount(String uid) {
    return alertsStream(uid).map((list) => list.where((a) => !a.seen).length);
  }

  /// Recent temperature history for rate-of-change (ML stale/unstable check).
  Future<List<TemperatureReading>> recentTemperatures(
    String uid, {
    int limit = 6,
  }) async {
    final snap = await tempHistory(uid).limitToLast(limit).get();
    final v = snap.value;
    if (v is! Map) return <TemperatureReading>[];
    final out = <TemperatureReading>[];
    for (final value in v.values) {
      if (value is Map) {
        final r = TemperatureReading.fromMap(
          Map<dynamic, dynamic>.from(value),
        );
        if (r != null) out.add(r);
      }
    }
    out.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return out;
  }

  /// °C per hour from oldest→newest sample, null when insufficient data.
  static double? ratePerHour(List<TemperatureReading> samples) {
    if (samples.length < 2) return null;
    final first = samples.first;
    final last = samples.last;
    final hours =
        last.updatedAt.difference(first.updatedAt).inSeconds / 3600.0;
    if (hours <= 0) return null;
    return (last.valueC - first.valueC) / hours;
  }

  Future<List<CloudFeedLog>> recentFeedLogs(String uid, {int limit = 300}) async {
    final snap = await logs(uid).limitToLast(limit).get();
    final v = snap.value;
    if (v is! Map) return <CloudFeedLog>[];
    final out = <CloudFeedLog>[];
    for (final value in v.values) {
      if (value is Map) {
        final log = CloudFeedLog.fromMap(Map<dynamic, dynamic>.from(value));
        if (log != null) out.add(log);
      }
    }
    out.sort((a, b) => b.fedAt.compareTo(a.fedAt));
    return out;
  }

  Future<List<CloudSchedule>> recentSchedules(String uid) async {
    final snap = await schedules(uid).get();
    final v = snap.value;
    if (v is! Map) return <CloudSchedule>[];
    final out = <CloudSchedule>[];
    for (final value in v.values) {
      if (value is Map) {
        final schedule =
            CloudSchedule.fromMap(Map<dynamic, dynamic>.from(value));
        if (schedule != null) out.add(schedule);
      }
    }
    return out;
  }

  Future<List<AlertItem>> recentAlerts(String uid, {int limit = 100}) async {
    final snap = await alerts(uid).limitToLast(limit).get();
    final v = snap.value;
    if (v is! Map) return <AlertItem>[];
    final out = <AlertItem>[];
    v.forEach((key, value) {
      if (value is Map) {
        final item =
            AlertItem.fromEntry('$key', Map<dynamic, dynamic>.from(value));
        if (item != null) out.add(item);
      }
    });
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  // ---------- Writes (app -> cloud, errors propagate) ----------

  Future<void> pushTemperature({
    required String uid,
    required double valueC,
  }) async {
    final now = DateTime.now();
    await tempCurrent(uid).set(<String, Object?>{
      'value': valueC,
      'updatedAt': now.millisecondsSinceEpoch,
    });
    final ref = tempHistory(uid).push();
    await ref.set(<String, Object?>{
      'value': valueC,
      'at': now.millisecondsSinceEpoch,
    });
    // Best-effort trim: keep last 500 history entries.
    unawaited(trimList(tempHistory(uid), keep: 500));
  }

  /// Returns the cloud push key so callers can delete/disable later.
  /// Throws on failure (callers must handle).
  Future<String> mirrorSchedule({
    required String uid,
    required TimeOfDay time,
    double portion = 1.0,
    String createdBy = 'app',
  }) async {
    final ref = schedules(uid).push();
    await ref.set(<String, Object?>{
      'hour': time.hour,
      'minute': time.minute,
      'portion': portion,
      'enabled': true,
      'createdBy': createdBy,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    final key = ref.key;
    if (key == null) throw StateError('Failed to create schedule key');
    return key;
  }

  Future<void> deleteSchedule({
    required String uid,
    required String cloudKey,
  }) async {
    await schedules(uid).child(cloudKey).remove();
  }

  Future<void> clearSchedules({required String uid}) async {
    await schedules(uid).remove();
  }

  Future<void> mirrorLog({
    required String uid,
    required String source,
    double portion = 1.0,
  }) async {
    // FROZEN: fedAt is millis-epoch INT (chart standard).
    await logs(uid).push().set(<String, Object?>{
      'fedAt': DateTime.now().millisecondsSinceEpoch,
      'source': source,
      'portion': portion,
    });
    unawaited(trimList(logs(uid), keep: 300));
  }

  /// Command the ESP32 polls: `GET users/{uid}/feeder/command`.
  /// Uses update (not set-overwrite race) with full payload.
  Future<void> sendFeedCommand({
    required String uid,
    required double portion,
    required String requestedBy,
  }) async {
    await command(uid).set(<String, Object?>{
      'action': 'feedNow',
      'portion': portion,
      'requestedAt': DateTime.now().millisecondsSinceEpoch,
      'requestedBy': requestedBy,
    });
  }

  Future<void> pushAlert({
    required String uid,
    required String type,
    required String message,
  }) async {
    await alerts(uid).push().set(<String, Object?>{
      'type': type,
      'message': message,
      'at': DateTime.now().millisecondsSinceEpoch,
      'seen': false,
    });
    unawaited(trimList(alerts(uid), keep: 100));
  }

  Future<void> markAlertSeen(String uid, String key) async {
    await alerts(uid).child(key).update(<String, Object?>{'seen': true});
  }

  Future<void> markAllAlertsSeen(String uid) async {
    await alerts(uid).runTransaction((current) {
      if (current == null) return Transaction.abort();
      if (current is! Map) return Transaction.abort();
      final updated = Map<dynamic, dynamic>.from(current);
      for (final key in updated.keys) {
        final item = updated[key];
        if (item is Map) {
          final m = Map<dynamic, dynamic>.from(item);
          m['seen'] = true;
          updated[key] = m;
        }
      }
      return Transaction.success(updated);
    });
  }

  /// Keep only the newest [keep] children under [ref].
  Future<void> trimList(DatabaseReference ref, {required int keep}) async {
    try {
      final snap = await ref.limitToLast(keep + 50).get();
      final v = snap.value;
      if (v is! Map || v.length <= keep) return;
      final keys = v.keys.map((e) => '$e').toList();
      // RTDB limitToLast returns in key order (chronological for push ids).
      final overflow = keys.length - keep;
      for (var i = 0; i < overflow; i++) {
        try {
          await ref.child(keys[i]).remove();
        } catch (_) {
          break;
        }
      }
    } catch (_) {
      // Best-effort only.
    }
  }
}
