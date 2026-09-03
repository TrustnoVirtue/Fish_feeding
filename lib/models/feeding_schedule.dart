import 'package:flutter/material.dart';

class FeedingSchedule {
  const FeedingSchedule({
    this.id,
    required this.time,
    this.cloudKey,
  });

  final int? id;

  final TimeOfDay time;

  /// RTDB push key (`users/{uid}/feeder/schedules/{key}`).
  /// Null when not yet mirrored (offline) — Firebase is source of truth.
  final String? cloudKey;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'hour': time.hour,
      'minute': time.minute,
      'cloud_key': cloudKey,
    };
  }

  factory FeedingSchedule.fromMap(Map<String, Object?> map) {
    return FeedingSchedule(
      id: map['id'] as int?,
      time: TimeOfDay(
        hour: map['hour'] as int? ?? 0,
        minute: map['minute'] as int? ?? 0,
      ),
      cloudKey: map['cloud_key'] as String?,
    );
  }

  FeedingSchedule copyWith({int? id, TimeOfDay? time, String? cloudKey}) {
    return FeedingSchedule(
      id: id ?? this.id,
      time: time ?? this.time,
      cloudKey: cloudKey ?? this.cloudKey,
    );
  }

  bool matches(TimeOfDay other) {
    return time.hour == other.hour && time.minute == other.minute;
  }
}
