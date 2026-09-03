/// On-device "ML" feeding intelligence for AquaSmart thesis.
///
/// Explainable rule-based model mapping real-time temperature to feeding
/// portion. Chosen over TFLite per thesis scope: deterministic, defensible
/// in defense, no training data required, runs offline.
///
/// Biological basis (tropical ornamentals): optimal 24-28C.
/// Cold/heat stress suppresses metabolism -> reduce/skip to avoid
/// overfeeding and organic waste accumulation (thesis objective 2).
enum FeedingLevel { normal, reduced, skip }

class FeedingDecision {
  const FeedingDecision({
    required this.portion,
    required this.shouldFeed,
    required this.reason,
    required this.level,
    this.alertType,
  });

  /// 0.0-1.0 fraction of normal portion.
  final double portion;
  final bool shouldFeed;
  final String reason;
  final FeedingLevel level;

  /// Non-null when the app should push an RTDB alert.
  final String? alertType;
}

class FeedingIntelligence {
  const FeedingIntelligence._();

  /// Evaluate temperature into a feeding decision.
  ///
  /// [tempC] null = no data -> default portion (fail-open for demo).
  /// [deltaPerHour] optional rate-of-change; |dT|>2C/hr holds feeding
  /// because rapid swings indicate instability.
  static FeedingDecision evaluate(
    double? tempC, {
    double? deltaPerHour,
  }) {
    if (tempC == null || tempC.isNaN) {
      return const FeedingDecision(
        portion: 1.0,
        shouldFeed: true,
        reason: 'No temperature data — default portion.',
        level: FeedingLevel.normal,
      );
    }

    if (deltaPerHour != null && deltaPerHour.abs() > 2.0) {
      return FeedingDecision(
        portion: 0.0,
        shouldFeed: false,
        reason:
            'Temperature changing fast (${deltaPerHour.toStringAsFixed(1)}°C/hr) — hold feeding.',
        level: FeedingLevel.skip,
        alertType: 'temp_unstable',
      );
    }

    if (tempC < 20 || tempC > 32) {
      return FeedingDecision(
        portion: 0.0,
        shouldFeed: false,
        reason:
            'Critical temperature ${tempC.toStringAsFixed(1)}°C — skip feeding, check heater/chiller.',
        level: FeedingLevel.skip,
        alertType: tempC < 20 ? 'temp_low' : 'temp_high',
      );
    }
    if (tempC < 22 || tempC > 30) {
      return FeedingDecision(
        portion: 0.0,
        shouldFeed: false,
        reason:
            'Stress temperature ${tempC.toStringAsFixed(1)}°C — skip to prevent waste.',
        level: FeedingLevel.skip,
        alertType: tempC < 22 ? 'temp_low' : 'temp_high',
      );
    }
    if (tempC < 24 || tempC > 28) {
      return FeedingDecision(
        portion: 0.6,
        shouldFeed: true,
        reason:
            'Suboptimal ${tempC.toStringAsFixed(1)}°C — reduced portion (60%).',
        level: FeedingLevel.reduced,
        alertType: tempC < 24 ? 'temp_low_warn' : 'temp_high_warn',
      );
    }
    return FeedingDecision(
      portion: 1.0,
      shouldFeed: true,
      reason: 'Optimal ${tempC.toStringAsFixed(1)}°C — normal portion.',
      level: FeedingLevel.normal,
    );
  }
}
