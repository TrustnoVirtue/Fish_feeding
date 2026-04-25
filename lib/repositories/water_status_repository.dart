import 'package:flutter/material.dart';

import '../models/dashboard_models.dart';

class WaterStatusRepository {
  const WaterStatusRepository();

  List<WaterMetricData> getMetrics() {
    return const <WaterMetricData>[
      WaterMetricData(label: 'pH Level', value: 'N/A', icon: Icons.science),
      WaterMetricData(
        label: 'Temperature',
        value: 'N/A',
        icon: Icons.thermostat,
      ),
      WaterMetricData(
        label: 'Turbidity',
        value: 'N/A',
        icon: Icons.water_drop,
      ),
      WaterMetricData(
        label: 'Water Quality',
        value: 'N/A',
        icon: Icons.health_and_safety,
      ),
    ];
  }
}
