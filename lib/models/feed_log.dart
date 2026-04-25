class FeedLog {
  const FeedLog({
    this.id,
    required this.fedAt,
    required this.source,
  });

  final int? id;
  final DateTime fedAt;
  final String source;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'fed_at': fedAt.toIso8601String(),
      'source': source,
    };
  }

  factory FeedLog.fromMap(Map<String, Object?> map) {
    return FeedLog(
      id: map['id'] as int?,
      fedAt: DateTime.parse(map['fed_at'] as String),
      source: map['source'] as String? ?? 'manual',
    );
  }
}
