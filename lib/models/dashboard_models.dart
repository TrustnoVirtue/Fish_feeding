import 'package:flutter/material.dart';

enum TankCardType { info, action }

class DashboardCardData {
  const DashboardCardData({
    required this.title,
    required this.icon,
    this.content,
    this.cardType = TankCardType.info,
  });

  final String title;
  final IconData icon;
  final String? content;
  final TankCardType cardType;
}

class WaterMetricData {
  const WaterMetricData({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;
}

class FeedingDashboardData {
  const FeedingDashboardData({
    required this.scheduleCount,
    this.lastFedAt,
  });

  final int scheduleCount;
  final DateTime? lastFedAt;
}
