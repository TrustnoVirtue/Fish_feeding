import 'package:flutter/material.dart';

class FeedingSchedule {
  const FeedingSchedule({
    this.id,
    required this.time,
  });

  final int? id;

  final TimeOfDay time;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'hour': time.hour,
      'minute': time.minute,
    };
  }

  factory FeedingSchedule.fromMap(Map<String, Object?> map) {
    return FeedingSchedule(
      id: map['id'] as int?,
      time: TimeOfDay(
        hour: map['hour'] as int? ?? 0,
        minute: map['minute'] as int? ?? 0,
      ),
    );
  }

  bool matches(TimeOfDay other) {
    return time.hour == other.hour && time.minute == other.minute;
  }
}
