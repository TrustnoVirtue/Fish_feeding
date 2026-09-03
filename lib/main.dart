import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'auth_gate.dart';
import 'feeding_timer.dart';
import 'models/cloud_models.dart';
import 'models/dashboard_models.dart';
import 'repositories/feeding_repository.dart';
import 'services/auth_service.dart';
import 'services/feeding_intelligence.dart';
import 'services/mock_sensor_service.dart';
import 'services/rtdb_service.dart';
import 'water_status.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (e) {
    runApp(FirebaseErrorApp(error: e.toString()));
    return;
  }
  runApp(const MyApp());
}

/// Shown when Firebase fails to init (e.g. missing google-services.json).
class FirebaseErrorApp extends StatelessWidget {
  const FirebaseErrorApp({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error, size: 48, color: Colors.red),
                const SizedBox(height: 12),
                const Text(
                  'Firebase init failed',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                const Text(
                  'Android: place google-services.json in android/app/ and rebuild.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
      home: const AuthGate(),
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
  final AuthService _auth = AuthService();
  final RtdbService _rtdb = RtdbService();
  final MockSensorService _mock = MockSensorService();
  FeedingDashboardData? _dashboardData;
  bool _isLoading = true;
  bool _mockOn = false;
  TemperatureReading? _latestTemp;
  StreamSubscription<TemperatureReading?>? _tempSub;

  String? get _uid => _auth.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
    _subscribeTemp();
  }

  void _subscribeTemp() {
    final uid = _uid;
    if (uid == null) return;
    _tempSub?.cancel();
    // Cache latest temp outside build (no setState-in-build side effects).
    _tempSub = _rtdb.temperatureStream(uid).listen((reading) {
      _latestTemp = reading;
    });
  }

  @override
  void dispose() {
    _tempSub?.cancel();
    _mock.stop();
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    FeedingDashboardData dashboardData;
    try {
      dashboardData = await _repository.getDashboardData();
    } catch (_) {
      dashboardData = const FeedingDashboardData(scheduleCount: 0);
    }
    if (!mounted) return;
    setState(() {
      _dashboardData = dashboardData;
      _isLoading = false;
    });
  }

  Future<({double? tempC, double? rate, bool stale})> _tempAndRate() async {
    final uid = _uid;
    if (uid == null) return (tempC: null, rate: null, stale: false);
    // Prefer fresh stream cache; stale cache is NOT fed as fresh.
    if (_latestTemp != null && !_latestTemp!.isStale) {
      double? rate;
      try {
        final hist = await _rtdb.recentTemperatures(uid, limit: 6);
        rate = RtdbService.ratePerHour(hist);
      } catch (_) {}
      return (tempC: _latestTemp!.valueC, rate: rate, stale: false);
    }
    try {
      final snap = await _rtdb.tempCurrent(uid).get();
      final v = snap.value;
      if (v is Map) {
        final reading = TemperatureReading.fromMap(
          Map<dynamic, dynamic>.from(v),
        );
        if (reading != null && !reading.isStale) {
          _latestTemp = reading;
          final hist = await _rtdb.recentTemperatures(uid, limit: 6);
          return (
            tempC: reading.valueC,
            rate: RtdbService.ratePerHour(hist),
            stale: false,
          );
        }
        if (reading != null) {
          _latestTemp = reading;
          return (tempC: null, rate: null, stale: true);
        }
      }
    } catch (_) {}
    final hadStale = _latestTemp != null;
    return (tempC: null, rate: null, stale: hadStale);
  }

  Future<void> _recordManualFeed() async {
    final uid = _uid;
    if (uid == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in first.')),
      );
      return;
    }
    final temp = await _tempAndRate();
    if (temp.stale) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sensor data stale — check ESP32/mock, using default.'),
        ),
      );
    }
    final decision = FeedingIntelligence.evaluate(
      temp.tempC,
      deltaPerHour: temp.rate,
    );

    if (!decision.shouldFeed) {
      try {
        await _rtdb.pushAlert(
          uid: uid,
          type: decision.alertType ?? 'feed_skipped',
          message: 'Feed skipped: ${decision.reason}',
        );
      } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Skipped: ${decision.reason}')),
      );
      return;
    }

    final source = decision.level == FeedingLevel.normal
        ? 'manual feed'
        : 'manual feed (${decision.reason})';
    // Local first (offline-safe), then cloud. Report each honestly.
    try {
      await _repository.recordFeedEvent(
        source: source,
        portion: decision.portion,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save locally.')),
      );
      return;
    }
    var cloudOk = true;
    try {
      await _rtdb.mirrorLog(uid: uid, source: source, portion: decision.portion);
      await _rtdb.sendFeedCommand(
        uid: uid,
        portion: decision.portion,
        requestedBy: _auth.currentUser?.email ?? 'app',
      );
    } catch (_) {
      cloudOk = false;
    }

    await _loadDashboardData();
    if (!mounted) return;
    if (!cloudOk) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved locally, Firebase sync failed — will retry.'),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          decision.level == FeedingLevel.normal
              ? 'Fed (normal portion) — synced to Firebase.'
              : 'Fed reduced: ${decision.reason} — synced.',
        ),
      ),
    );
  }

  Future<void> _toggleMock(bool value) async {
    final uid = _uid;
    if (uid == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in first.')),
      );
      return;
    }
    if (value) {
      // Guard against overwriting a live ESP32 feed.
      try {
        final snap = await _rtdb.tempCurrent(uid).get();
        final v = snap.value;
        if (v is Map) {
          final reading = TemperatureReading.fromMap(
            Map<dynamic, dynamic>.from(v),
          );
          if (reading != null && !reading.isStale && mounted) {
            final proceed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Real sensor active'),
                content: Text(
                  'Live reading ${reading.valueC.toStringAsFixed(1)}°C '
                  'updated just now. Mock will overwrite it. Continue?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Use mock'),
                  ),
                ],
              ),
            );
            if (proceed != true) return;
          }
        }
      } catch (_) {}
      setState(() => _mockOn = true);
      _mock.start(uid);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Simulated sensor ON — writing to Firebase')),
      );
    } else {
      setState(() => _mockOn = false);
      _mock.stop();
    }
  }

  Future<void> _showAlerts() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final snap = await _rtdb.alerts(uid).limitToLast(20).get();
      final v = snap.value;
      final items = <AlertItem>[];
      if (v is Map) {
        v.forEach((key, value) {
          if (value is Map) {
            final item = AlertItem.fromEntry(
              '$key',
              Map<dynamic, dynamic>.from(value),
            );
            if (item != null) items.add(item);
          }
        });
        items.sort((a, b) => b.at.compareTo(a.at));
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Alerts'),
          content: SizedBox(
            width: double.maxFinite,
            child: items.isEmpty
                ? const Text('No alerts yet.')
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final a = items[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          a.seen
                              ? Icons.notifications_none
                              : Icons.notifications_active,
                          color: a.seen ? Colors.grey : Colors.orange,
                        ),
                        title: Text(a.message),
                        subtitle: Text(
                          '${a.type} • ${a.at.month}/${a.at.day} ${a.at.hour.toString().padLeft(2, '0')}:${a.at.minute.toString().padLeft(2, '0')}',
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            if (items.any((a) => !a.seen))
              TextButton(
                onPressed: () async {
                  try {
                    final uid2 = _uid;
                    if (uid2 != null) {
                      await _rtdb.markAllAlertsSeen(uid2);
                    }
                  } catch (_) {}
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('Mark all seen'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load alerts: $e')),
      );
    }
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
    final user = _auth.currentUser;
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
        centerTitle: false,
        leadingWidth: 60,
        title: const Text(
          'AquaSmart',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
        actions: [
          if (_uid != null)
            StreamBuilder<int>(
              stream: _rtdb.unseenAlertCount(_uid!),
              builder: (context, snap) {
              final count = snap.data ?? 0;
              return Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.notifications, color: Colors.black87),
                    onPressed: _showAlerts,
                  ),
                  if (count > 0)
                    Positioned(
                      right: 8,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onSelected: (value) async {
              if (value == 'logout') {
                _mock.stop();
                await _auth.signOut();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'user',
                enabled: false,
                child: Text(user?.email ?? 'Anonymous'),
              ),
              const PopupMenuItem(value: 'logout', child: Text('Sign out')),
            ],
          ),
        ],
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
                    if (_uid == null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        color: Colors.white,
                        child: const Text('Please sign in to view live data.'),
                      )
                    else
                      StreamBuilder<TemperatureReading?>(
                        stream: _rtdb.temperatureStream(_uid!),
                        builder: (context, snap) {
                          final temp = snap.data;
                          // Stale is shown but NOT fed as fresh (ML gets null).
                          final effectiveTemp = (temp != null && !temp.isStale)
                              ? temp.valueC
                              : null;
                          final metrics = <WaterMetricData>[
                            WaterMetricData(
                              label: 'Temp',
                              value: temp == null
                                  ? 'N/A'
                                  : '${temp.valueC.toStringAsFixed(1)}°C${temp.isStale ? ' (stale)' : ''}',
                              icon: Icons.thermostat,
                            ),
                            const WaterMetricData(
                              label: 'pH',
                              value: 'N/A',
                              icon: Icons.science,
                            ),
                            const WaterMetricData(
                              label: 'Turbidity',
                              value: 'N/A',
                              icon: Icons.water_drop,
                            ),
                            WaterMetricData(
                              label: 'Quality',
                              value: effectiveTemp == null
                                  ? 'N/A'
                                  : FeedingIntelligence.evaluate(
                                              effectiveTemp,
                                            ).level ==
                                            FeedingLevel.normal
                                        ? 'Good'
                                        : 'Check',
                              icon: Icons.health_and_safety,
                            ),
                          ];
                          final decision = FeedingIntelligence.evaluate(
                            effectiveTemp,
                          );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              WaterStatusPreviewCard(
                                metrics: metrics,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (context) =>
                                          const WaterStatusPage(),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(12),
                                color: Colors.white,
                                child: Text(
                                  temp != null && temp.isStale
                                      ? 'Sensor stale (>2 min) — showing last value, ML paused.'
                                      : 'ML: ${decision.reason}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.blueGrey,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    const SizedBox(height: 16),
                    Container(
                      color: Colors.white,
                      child: SwitchListTile(
                        title: const Text('Simulate sensor (mock ESP32)'),
                        subtitle: const Text(
                          'Turn off once hardware is live',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _mockOn,
                        onChanged: _toggleMock,
                      ),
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
              color: Colors.black.withValues(alpha: 0.08),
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
    final safe = metrics.length >= 4
        ? metrics
        : <WaterMetricData>[
            ...metrics,
            for (var i = metrics.length; i < 4; i++)
              const WaterMetricData(label: '-', value: 'N/A', icon: Icons.help),
          ];
    return GestureDetector(
      onTap: onTap,
      child: Container(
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
              children: [
                Expanded(child: WaterMetricTile(metric: safe[0])),
                const SizedBox(width: 12),
                Expanded(child: WaterMetricTile(metric: safe[1])),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: WaterMetricTile(metric: safe[2])),
                const SizedBox(width: 12),
                Expanded(child: WaterMetricTile(metric: safe[3])),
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
