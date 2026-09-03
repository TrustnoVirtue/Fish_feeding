import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'models/cloud_models.dart';
import 'models/dashboard_models.dart';
import 'services/feeding_intelligence.dart';
import 'services/rtdb_service.dart';

/// Live water status from RTDB `users/{uid}/sensors/temperature/current`.
/// pH/turbidity remain N/A until those sensors are added to ESP32.
/// Firebase is source of truth; stale readings are labeled and NOT fed to ML.
class WaterStatusPage extends StatefulWidget {
  const WaterStatusPage({super.key});

  @override
  State<WaterStatusPage> createState() => _WaterStatusPageState();
}

class _WaterStatusPageState extends State<WaterStatusPage> {
  late final RtdbService _rtdb = RtdbService();
  late final String? _uid = FirebaseAuth.instance.currentUser?.uid;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAF3F8),
      appBar: AppBar(
        title: const Text('Water Status'),
        backgroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _uid == null
            ? const Center(child: Text('Please sign in to view live data.'))
            : StreamBuilder<TemperatureReading?>(
                stream: _rtdb.temperatureStream(_uid!),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final temp = snapshot.data;
                  final effectiveTemp =
                      (temp != null && !temp.isStale) ? temp.valueC : null;
                  final decision = FeedingIntelligence.evaluate(effectiveTemp);
                  final metrics = <WaterMetricData>[
                    WaterMetricData(
                      label: 'Temperature',
                      value: temp == null
                          ? 'N/A'
                          : '${temp.valueC.toStringAsFixed(1)}°C${temp.isStale ? ' (stale)' : ''}',
                      icon: Icons.thermostat,
                    ),
                    const WaterMetricData(
                      label: 'pH Level',
                      value: 'N/A',
                      icon: Icons.science,
                    ),
                    const WaterMetricData(
                      label: 'Turbidity',
                      value: 'N/A',
                      icon: Icons.water_drop,
                    ),
                    WaterMetricData(
                      label: 'Water Quality',
                      value: effectiveTemp == null
                          ? 'N/A'
                          : decision.level == FeedingLevel.normal
                              ? 'Good'
                              : 'Check',
                      icon: Icons.health_and_safety,
                    ),
                  ];

                  return ListView(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        color: Colors.white,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              temp == null
                                  ? 'No live data yet. Turn on "Simulate sensor" on the dashboard or connect ESP32.'
                                  : 'Updated: ${temp.updatedAt.month}/${temp.updatedAt.day} '
                                      '${temp.updatedAt.hour.toString().padLeft(2, '0')}:${temp.updatedAt.minute.toString().padLeft(2, '0')}'
                                      '${temp.isStale ? ' • STALE (>2 min)' : ' • live'}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.blueGrey,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              temp != null && temp.isStale
                                  ? 'Sensor stale — ML paused until fresh data.'
                                  : 'ML: ${decision.reason}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      ...metrics.map((m) => Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WaterInfoCard(metric: m),
                          )),
                    ],
                  );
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
            color: Colors.black.withValues(alpha: 0.08),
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
