/// Local feed-log row (offline mirror of RTDB `feeder/logs`).
/// Portion is fraction of normal (1.0 = 100%, 0.6 = reduced).
/// SQLite keeps ISO-8601 TEXT for fed_at; RTDB uses millis INT.
class FeedLog {
  const FeedLog({
    this.id,
    required this.fedAt,
    required this.source,
    this.portion = 1.0,
  });

  final int? id;
  final DateTime fedAt;
  final String source;
  final double portion;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'fed_at': fedAt.toIso8601String(),
      'source': source,
      'portion': portion,
    };
  }

  factory FeedLog.fromMap(Map<String, Object?> map) {
    DateTime fedAt;
    try {
      fedAt = DateTime.parse(map['fed_at'] as String);
    } catch (_) {
      fedAt = DateTime.now();
    }
    final rawPortion = map['portion'];
    double portion = 1.0;
    if (rawPortion is num) {
      portion = rawPortion.toDouble();
    } else if (rawPortion != null) {
      portion = double.tryParse('$rawPortion') ?? 1.0;
    }
    return FeedLog(
      id: map['id'] as int?,
      fedAt: fedAt,
      source: map['source'] as String? ?? 'manual',
      portion: portion,
    );
  }
}
