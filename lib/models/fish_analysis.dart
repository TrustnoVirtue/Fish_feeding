class FishAnalysis {
  const FishAnalysis({
    required this.text,
    required this.analyzedAt,
    required this.model,
  });

  final String text;
  final DateTime analyzedAt;
  final String model;

  Map<String, Object?> toJson() => {
        'text': text,
        'analyzed_at': analyzedAt.toIso8601String(),
        'model': model,
      };

  static FishAnalysis? fromJson(Object? value) {
    if (value is! Map) return null;
    final text = value['text'];
    final analyzedAt = value['analyzed_at'];
    if (text is! String || text.trim().isEmpty) return null;
    if (analyzedAt is! String) return null;
    final at = DateTime.tryParse(analyzedAt);
    if (at == null) return null;
    final model = value['model'];
    return FishAnalysis(
      text: text.trim(),
      analyzedAt: at,
      model: model is String ? model : '',
    );
  }
}
