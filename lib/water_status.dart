import 'package:flutter/material.dart';

import 'models/dashboard_models.dart';
import 'repositories/water_status_repository.dart';

class WaterStatusPage extends StatelessWidget {
  const WaterStatusPage({super.key});

  static const WaterStatusRepository _repository = WaterStatusRepository();

  @override
  Widget build(BuildContext context) {
    final metrics = _repository.getMetrics();

    return Scaffold(
      backgroundColor: const Color(0xFFEAF3F8),
      appBar: AppBar(
        title: const Text('Water Status'),
        backgroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView.separated(
          itemCount: metrics.length,
          separatorBuilder: (_, __) => const SizedBox(height: 16),
          itemBuilder: (context, index) {
            return WaterInfoCard(metric: metrics[index]);
          },
        ),
      ),
    );
  }
}

class WaterInfoCard extends StatelessWidget {
  const WaterInfoCard({
    super.key,
    required this.metric,
  });

  final WaterMetricData metric;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(metric.icon, color: Colors.blueGrey, size: 28),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              metric.label,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            metric.value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}
