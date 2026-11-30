import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_theme.dart';
import 'auth_gate.dart';
import 'feeding_timer.dart';
import 'models/cloud_models.dart';
import 'models/dashboard_models.dart';
import 'repositories/feeding_repository.dart';
import 'services/auth_service.dart';
import 'settings_page.dart';
import 'services/feeding_intelligence.dart';
import 'services/local_ai_service.dart';
import 'services/mock_sensor_service.dart';
import 'services/rtdb_service.dart';
import 'summary_dialog.dart';
import 'water_status.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    await LocalAiService.initialize();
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
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.08), shape: BoxShape.circle),
                    child: const Icon(Icons.error_outline_rounded, size: 32, color: Colors.red),
                  ),
                  const SizedBox(height: 16),
                  const Text('Firebase init failed', style: AppTheme.title),
                  const SizedBox(height: 8),
                  Text(error, textAlign: TextAlign.center, style: AppTheme.body2.copyWith(color: AppTheme.lightText)),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(12)),
                    child: const Text('Android: place google-services.json in android/app/ and rebuild.', textAlign: TextAlign.center, style: AppTheme.caption),
                  ),
                ],
              ),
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
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AquaSmart',
      theme: AppTheme.theme,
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
            final item = AlertItem.fromEntry('$key', Map<dynamic, dynamic>.from(value));
            if (item != null) items.add(item);
          }
        });
        items.sort((a, b) => b.at.compareTo(a.at));
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          backgroundColor: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.notifications_rounded, color: AppTheme.primary, size: 18)),
                  const SizedBox(width: 10),
                  const Text('Alerts', style: AppTheme.title),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => Navigator.pop(context)),
                ]),
                const SizedBox(height: 4),
                Text('${items.length} notification${items.length == 1 ? '' : 's'}', style: AppTheme.caption),
                const Divider(height: 20),
                Flexible(
                  child: items.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(children: [
                            Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: AppTheme.notWhite, shape: BoxShape.circle), child: const Icon(Icons.notifications_off_outlined, color: AppTheme.lightText)),
                            const SizedBox(height: 12),
                            const Text('No alerts yet.', style: AppTheme.body2),
                            const SizedBox(height: 4),
                            Text('Feeding skips and temp warnings appear here.', style: AppTheme.caption.copyWith(fontSize: 11), textAlign: TextAlign.center),
                          ]),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 48),
                          itemBuilder: (context, i) {
                            final a = items[i];
                            final isNew = !a.seen;
                            return Material(
                              color: Colors.transparent,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Container(
                                  width: 36, height: 36,
                                  decoration: BoxDecoration(color: isNew ? const Color(0xFFFFF3E0) : AppTheme.notWhite, borderRadius: BorderRadius.circular(10)),
                                  child: Icon(isNew ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded, color: isNew ? const Color(0xFFEF6C00) : AppTheme.grey, size: 18),
                                ),
                                title: Text(a.message, style: AppTheme.body2.copyWith(fontWeight: isNew ? FontWeight.w600 : FontWeight.w400, fontSize: 13)),
                                subtitle: Text('${a.type} • ${a.at.month}/${a.at.day} ${a.at.hour.toString().padLeft(2, '0')}:${a.at.minute.toString().padLeft(2, '0')}', style: AppTheme.caption.copyWith(fontSize: 11)),
                                trailing: isNew ? Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFEF6C00), shape: BoxShape.circle)) : null,
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  if (items.any((a) => !a.seen))
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          try { final uid2 = _uid; if (uid2 != null) await _rtdb.markAllAlertsSeen(uid2); } catch (_) {}
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('Mark all seen'),
                      ),
                    ),
                  if (items.any((a) => !a.seen)) const SizedBox(width: 10),
                  Expanded(child: ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load alerts: $e')));
    }
  }

  String _buildTimerSummary() {
    final data = _dashboardData;
    if (data == null || data.scheduleCount == 0) return 'No saved schedules';
    return '${data.scheduleCount} saved schedule${data.scheduleCount == 1 ? '' : 's'}';
  }

  String _buildFeedSummary() {
    final lastFedAt = _dashboardData?.lastFedAt;
    if (lastFedAt == null) return 'No recent feed';
    final month = lastFedAt.month.toString().padLeft(2, '0');
    final day = lastFedAt.day.toString().padLeft(2, '0');
    final hour = lastFedAt.hour.toString().padLeft(2, '0');
    final minute = lastFedAt.minute.toString().padLeft(2, '0');
    return '$month/$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    final feedingTimerCard = DashboardCardData(title: 'Feeding Timer', icon: Icons.schedule_rounded, content: _buildTimerSummary());
    final feedNowCard = DashboardCardData(title: 'Feed Now', icon: Icons.restaurant_rounded, content: _buildFeedSummary(), cardType: TankCardType.action);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 16,
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.water_drop_rounded, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AquaSmart', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
            Text('IoT Fish Care', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: AppTheme.lightText, letterSpacing: 0.4)),
          ]),
        ]),
        actions: [
          IconButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsPage(),
                ),
              );
            },
            style: IconButton.styleFrom(
              backgroundColor: AppTheme.notWhite,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.settings_outlined,
                color: AppTheme.darkerText, size: 20),
          ),
          if (_uid != null)
            StreamBuilder<int>(
              stream: _rtdb.unseenAlertCount(_uid!),
              builder: (context, snap) {
                final count = snap.data ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Stack(clipBehavior: Clip.none, children: [
                    IconButton(
                      onPressed: _showAlerts,
                      style: IconButton.styleFrom(backgroundColor: AppTheme.notWhite, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      icon: const Icon(Icons.notifications_none_rounded, color: AppTheme.darkerText, size: 20),
                    ),
                    if (count > 0)
                      Positioned(
                        right: 2, top: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
                          constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                          child: Text('$count', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700, height: 1.1)),
                        ),
                      ),
                  ]),
                );
              },
            ),
          PopupMenuButton<String>(
            icon: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppTheme.notWhite, width: 2)),
              child: CircleAvatar(radius: 14, backgroundColor: AppTheme.primaryLight, child: Text((user?.email ?? 'A')[0].toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primary))),
            ),
            offset: const Offset(0, 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (v) async {
              if (v == 'logout') {
                _mock.stop();
                await _auth.signOut();
              } else if (v == 'settings' && mounted) {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsPage(),
                  ),
                );
              }
            },
            itemBuilder: (c) => [
              PopupMenuItem(enabled: false, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(user?.email ?? 'Anonymous', style: AppTheme.body2.copyWith(fontWeight: FontWeight.w600)), Text(user?.uid.substring(0, 6) ?? '', style: AppTheme.caption.copyWith(fontSize: 11))])),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'settings', child: Row(children: [Icon(Icons.settings_outlined, size: 18), SizedBox(width: 8), Text('Settings')])),
              const PopupMenuItem(value: 'logout', child: Row(children: [Icon(Icons.logout_rounded, size: 18), SizedBox(width: 8), Text('Sign out')])),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : RefreshIndicator(
              color: AppTheme.primary,
              onRefresh: _loadDashboardData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  // Greeting — template's fitness app header style
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14, left: 2),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Good ${_greeting()} 👋', style: AppTheme.caption.copyWith(fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: AppTheme.lightText)),
                      const SizedBox(height: 2),
                      Text(user?.email?.split('@').first ?? 'Welcome back', style: const TextStyle(fontFamily: AppTheme.fontName, fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.darkerText, letterSpacing: -0.5)),
                    ]),
                  ),
                  DashboardCard(
                    data: feedingTimerCard,
                    onTap: () async { await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FeedingTimerPage())); await _loadDashboardData(); },
                  ),
                  const SizedBox(height: 14),
                  DashboardCard(data: feedNowCard, onActionPressed: _recordManualFeed),
                  const SizedBox(height: 14),
                  DashboardCard(
                    data: const DashboardCardData(
                      title: 'AI Summary',
                      icon: Icons.auto_awesome_rounded,
                      content: 'Summarize all tank data on device',
                      cardType: TankCardType.action,
                    ),
                    actionLabel: 'Generate summary',
                    onActionPressed: () async {
                      final uid = _uid;
                      if (uid == null) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please sign in first.')),
                        );
                        return;
                      }
                      await showDialog<void>(
                        context: context,
                        builder: (_) => SummaryDialog(uid: uid),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  if (_uid == null)
                    AppCard(color: const Color(0xFFFFF8E1), padding: const EdgeInsets.all(14), child: Row(children: [Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFFEF6C00))), const SizedBox(width: 12), const Expanded(child: Text('Sign in to view live sensor data', style: AppTheme.body2))]))
                  else
                    StreamBuilder<TemperatureReading?>(
                      stream: _rtdb.temperatureStream(_uid!),
                      builder: (context, snap) {
                        final temp = snap.data;
                        final effectiveTemp = (temp != null && !temp.isStale) ? temp.valueC : null;
                        final metrics = <WaterMetricData>[
                          WaterMetricData(label: 'Temp', value: temp == null ? 'N/A' : '${temp.valueC.toStringAsFixed(1)}°C${temp.isStale ? ' • stale' : ''}', icon: Icons.thermostat_rounded),
                          const WaterMetricData(label: 'pH', value: 'N/A', icon: Icons.science_outlined),
                          const WaterMetricData(label: 'Turbidity', value: 'N/A', icon: Icons.water_drop_outlined),
                          WaterMetricData(label: 'Quality', value: effectiveTemp == null ? 'N/A' : FeedingIntelligence.evaluate(effectiveTemp).level == FeedingLevel.normal ? 'Good' : 'Check', icon: Icons.verified_outlined),
                        ];
                        final decision = FeedingIntelligence.evaluate(effectiveTemp);
                        final isStale = temp != null && temp.isStale;
                        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          WaterStatusPreviewCard(
                            metrics: metrics,
                            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const WaterStatusPage())),
                          ),
                          const SizedBox(height: 10),
                          AppCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            color: isStale ? const Color(0xFFFFF3E0) : Colors.white,
                            child: Row(children: [
                              Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: isStale ? const Color(0xFFFFE0B2) : AppTheme.primaryLight, borderRadius: BorderRadius.circular(9)), child: Icon(isStale ? Icons.warning_amber_rounded : Icons.lightbulb_outline_rounded, size: 16, color: isStale ? const Color(0xFFEF6C00) : AppTheme.primary)),
                              const SizedBox(width: 10),
                              Expanded(child: Text(isStale ? 'Sensor stale (>2 min) — showing last value, ML paused.' : 'ML: ${decision.reason}', style: AppTheme.body2.copyWith(fontSize: 12.5, height: 1.35, color: AppTheme.darkText))),
                            ]),
                          ),
                        ]);
                      },
                    ),
                  const SizedBox(height: 14),
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Material(
                      color: Colors.transparent,
                      child: SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        title: const Text('Simulate sensor', style: AppTheme.title),
                        subtitle: const Text('Write mock temps to Firebase until ESP32 is live', style: AppTheme.caption),
                        secondary: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: _mockOn ? AppTheme.accentLight : AppTheme.notWhite, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.memory_rounded, size: 18, color: _mockOn ? AppTheme.accent : AppTheme.grey)),
                        value: _mockOn,
                        activeThumbColor: AppTheme.primary,
                        onChanged: _toggleMock,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'morning';
    if (h < 17) return 'afternoon';
    return 'evening';
  }
}

class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.data,
    this.onTap,
    this.onActionPressed,
    this.actionLabel = 'Feed Now',
  });
  final DashboardCardData data;
  final VoidCallback? onTap;
  final VoidCallback? onActionPressed;
  final String actionLabel;
  @override
  Widget build(BuildContext context) {
    final isAction = data.cardType == TankCardType.action;
    return AppCard(
      onTap: isAction ? null : onTap,
      padding: EdgeInsets.all(isAction ? 18 : 18),
      child: isAction
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(12)), child: Icon(data.icon, size: 18, color: AppTheme.primary)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(data.title.toUpperCase(), style: AppTheme.caption.copyWith(fontSize: 10, letterSpacing: 1.0, fontWeight: FontWeight.w700)), const SizedBox(height: 2), Text(data.content ?? '', style: const TextStyle(fontFamily: AppTheme.fontName, fontSize: 17, fontWeight: FontWeight.w800, color: AppTheme.darkerText, letterSpacing: -0.3), maxLines: 1, overflow: TextOverflow.ellipsis)])),
                Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.pets_rounded, size: 16, color: AppTheme.primary)),
              ]),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onActionPressed,
                  icon: const Icon(Icons.restaurant_rounded, size: 18),
                  label: Text(actionLabel),
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                ),
              ),
            ])
          : Row(children: [
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(14)), child: Icon(data.icon, size: 22, color: AppTheme.primary)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(data.title.toUpperCase(), style: AppTheme.caption.copyWith(fontSize: 11, letterSpacing: 0.9, fontWeight: FontWeight.w600)), const SizedBox(height: 4), Text(data.content ?? '', style: const TextStyle(fontFamily: AppTheme.fontName, fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.darkerText)) ])),
              Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppTheme.white, shape: BoxShape.circle, border: Border.all(color: AppTheme.notWhite)), child: const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.lightText)),
            ]),
    );
  }
}

class WaterStatusPreviewCard extends StatelessWidget {
  const WaterStatusPreviewCard({super.key, required this.metrics, this.onTap});
  final List<WaterMetricData> metrics;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final safe = metrics.length >= 4 ? metrics : <WaterMetricData>[...metrics, for (var i = metrics.length; i < 4; i++) const WaterMetricData(label: '-', value: 'N/A', icon: Icons.help_outline_rounded)];
    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.water_drop_rounded, color: AppTheme.primary, size: 16)),
          const SizedBox(width: 9),
          const Text('Water Status', style: AppTheme.title),
          const Spacer(),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(20)), child: Row(mainAxisSize: MainAxisSize.min, children: [Text('View details', style: AppTheme.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w600)), const SizedBox(width: 4), Icon(Icons.arrow_forward_rounded, size: 12, color: AppTheme.lightText)])),
        ]),
        const SizedBox(height: 14),
        Row(children: [Expanded(child: WaterMetricTile(metric: safe[0])), const SizedBox(width: 10), Expanded(child: WaterMetricTile(metric: safe[1]))]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: WaterMetricTile(metric: safe[2])), const SizedBox(width: 10), Expanded(child: WaterMetricTile(metric: safe[3]))]),
      ]),
    );
  }
}

class WaterMetricTile extends StatelessWidget {
  const WaterMetricTile({super.key, required this.metric});
  final WaterMetricData metric;
  @override
  Widget build(BuildContext context) {
    final isTemp = metric.label.toLowerCase().contains('temp');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Container(padding: const EdgeInsets.all(7), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: Icon(metric.icon, size: 16, color: isTemp ? AppTheme.primary : AppTheme.grey)),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(metric.label, style: AppTheme.caption.copyWith(fontSize: 10, letterSpacing: 0.8, fontWeight: FontWeight.w700)), const SizedBox(height: 2), Text(metric.value, style: const TextStyle(fontFamily: AppTheme.fontName, fontSize: 13.5, fontWeight: FontWeight.w800, color: AppTheme.darkerText), maxLines: 1, overflow: TextOverflow.ellipsis)])),
      ]),
    );
  }
}
