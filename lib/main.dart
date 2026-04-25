import 'package:flutter/material.dart';

import 'feeding_timer.dart';
import 'models/dashboard_models.dart';
import 'repositories/feeding_repository.dart';
import 'water_status.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
        useMaterial3: true,
      ),
      home: const FishTankPage(),
    );
  }
}

class FishTankPage extends StatefulWidget {
  const FishTankPage({super.key});

  @override
  State<FishTankPage> createState() => _FishTankPageState();
}

class _FishTankPageState extends State<FishTankPage> {
  final FeedingRepository _repository = FeedingRepository();
  FeedingDashboardData? _dashboardData;
  bool _isLoading = true;

  static const List<WaterMetricData> previewMetrics = <WaterMetricData>[
    WaterMetricData(label: 'pH', value: 'N/A', icon: Icons.science),
    WaterMetricData(label: 'Temp', value: 'N/A', icon: Icons.thermostat),
    WaterMetricData(
      label: 'Turbidity',
      value: 'N/A',
      icon: Icons.water_drop,
    ),
    WaterMetricData(
      label: 'Quality',
      value: 'N/A',
      icon: Icons.health_and_safety,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    FeedingDashboardData dashboardData;

    try {
      dashboardData = await _repository.getDashboardData();
    } catch (_) {
      dashboardData = const FeedingDashboardData(scheduleCount: 0);
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _dashboardData = dashboardData;
      _isLoading = false;
    });
  }

  Future<void> _recordManualFeed() async {
    try {
      await _repository.recordFeedEvent(source: 'manual feed');
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the feed event.')),
      );
      return;
    }

    await _loadDashboardData();

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Feed event saved to local SQLite database.')),
    );
  }

  String _buildTimerSummary() {
    final data = _dashboardData;
    if (data == null || data.scheduleCount == 0) {
      return 'No saved schedules';
    }

    return '${data.scheduleCount} saved schedule${data.scheduleCount == 1 ? '' : 's'}';
  }

  String _buildFeedSummary() {
    final lastFedAt = _dashboardData?.lastFedAt;
    if (lastFedAt == null) {
      return 'No recent feed';
    }

    final month = lastFedAt.month.toString().padLeft(2, '0');
    final day = lastFedAt.day.toString().padLeft(2, '0');
    final hour = lastFedAt.hour.toString().padLeft(2, '0');
    final minute = lastFedAt.minute.toString().padLeft(2, '0');
    return '$month/$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final feedingTimerCard = DashboardCardData(
      title: 'Fish Feeding Timer',
      icon: Icons.timer,
      content: _buildTimerSummary(),
    );

    final feedNowCard = DashboardCardData(
      title: 'Feed Fish',
      icon: Icons.restaurant,
      content: _buildFeedSummary(),
      cardType: TankCardType.action,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFEAF3F8),
      appBar: AppBar(
        toolbarHeight: 70,
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: false, // Ensures text stays to the left
        leadingWidth: 60,
        title: const Text(
          'Fih feeding',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    DashboardCard(
                      data: feedingTimerCard,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (context) => const FeedingTimerPage(),
                          ),
                        );
                        await _loadDashboardData();
                      },
                    ),
                    const SizedBox(height: 16),
                    DashboardCard(
                      data: feedNowCard,
                      onActionPressed: _recordManualFeed,
                    ),
                    const SizedBox(height: 16),
                    WaterStatusPreviewCard(
                      metrics: previewMetrics,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (context) => const WaterStatusPage(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.data,
    this.onTap,
    this.onActionPressed,
  });

  final DashboardCardData data;
  final VoidCallback? onTap;
  final VoidCallback? onActionPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(
          minHeight: data.cardType == TankCardType.action ? 148 : 120,
        ),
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
        child: data.cardType == TankCardType.action
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    data.title,
                    style: const TextStyle(
                      fontSize: 14,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    data.content ?? '',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: onActionPressed,
                      icon: const Icon(Icons.pets),
                      label: const Text('Feed Now'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blueGrey,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 44),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Icon(data.icon, size: 32, color: Colors.blueGrey),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        data.title,
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data.content ?? '',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class WaterStatusPreviewCard extends StatelessWidget {
  const WaterStatusPreviewCard({
    super.key,
    required this.metrics,
    this.onTap,
  });

  final List<WaterMetricData> metrics;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.water, color: Colors.blueGrey),
                SizedBox(width: 8),
                Text(
                  'Water Status',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                WaterMetricTile(metric: metrics[0]),
                WaterMetricTile(metric: metrics[1]),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                WaterMetricTile(metric: metrics[2]),
                WaterMetricTile(metric: metrics[3]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class WaterMetricTile extends StatelessWidget {
  const WaterMetricTile({super.key, required this.metric});

  final WaterMetricData metric;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 140,
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        color: Color(0xFFF4F7FA),
        borderRadius: BorderRadius.zero,
      ),
      child: Column(
        children: [
          Text(
            metric.label,
            style: const TextStyle(
              color: Colors.grey,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            metric.value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
