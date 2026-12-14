import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'ai_summary_sheet.dart';
import 'app_theme.dart';
import 'camera_source_sheet.dart';
import 'first_run_permissions.dart';
import 'models/cloud_models.dart';
import 'remote_camera/cloud_remote_camera_page.dart';
import 'services/app_preferences.dart';
import 'services/auth_service.dart';
import 'services/notification_scheduler.dart';
import 'services/rtdb_service.dart';
import 'services/tank_status.dart';
import 'settings_page.dart';
import 'tank_camera_page.dart';
import 'water_status.dart';
import 'widgets/ai_orb.dart';
import 'widgets/sensor_card.dart';
import 'widgets/status_visuals.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final AuthService _auth = AuthService();
  final RtdbService _rtdb = RtdbService();

  String? _uid;
  String? _authError;
  bool _authLoading = true;

  SensorReading? _temperature;
  SensorReading? _ph;
  SensorReading? _turbidity;
  List<SensorReading> _tempHistory = const <SensorReading>[];

  StreamSubscription<SensorReading?>? _tempSub;
  StreamSubscription<SensorReading?>? _phSub;
  StreamSubscription<SensorReading?>? _turbiditySub;
  NotificationScheduler? _scheduler;

  @override
  void initState() {
    super.initState();
    _resolveAuth();
  }

  Future<void> _resolveAuth() async {
    try {
      final user = await _auth.ensureSignedIn();
      if (!mounted) return;
      setState(() {
        _uid = user.uid;
        _authError = null;
        _authLoading = false;
      });
      _subscribe(user.uid);
      _startScheduler(user.uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_maybeShowPermissions());
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _authError = AuthService.messageFor(error);
        _authLoading = false;
      });
    }
  }

  void _subscribe(String uid) {
    _tempSub?.cancel();
    _phSub?.cancel();
    _turbiditySub?.cancel();
    _tempSub = _rtdb.temperatureStream(uid).listen((reading) {
      if (mounted) setState(() => _temperature = reading);
    });
    _phSub = _rtdb.phStream(uid).listen((reading) {
      if (mounted) setState(() => _ph = reading);
    });
    _turbiditySub = _rtdb.turbidityStream(uid).listen((reading) {
      if (mounted) setState(() => _turbidity = reading);
    });
    unawaited(_loadHistory(uid));
  }

  Future<void> _loadHistory(String uid) async {
    try {
      final history = await _rtdb.recentTemperatures(uid, limit: 24);
      if (mounted) setState(() => _tempHistory = history);
    } catch (_) {
      // Sparkline is optional; live cards still work.
    }
  }

  void _startScheduler(String uid) {
    _scheduler?.dispose();
    _scheduler = NotificationScheduler(uid: uid);
    unawaited(_scheduler!.start());
  }

  Future<void> _maybeShowPermissions() async {
    try {
      if (await AppPreferences.permissionOnboardingSeen()) return;
      if (!mounted) return;
      await showFirstRunPermissions(context);
      await AppPreferences.setPermissionOnboardingSeen();
    } catch (_) {
      // Never block the dashboard on the onboarding prompt.
    }
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => SettingsPage(uid: _uid)),
    );
    if (!mounted) return;
    final uid = _uid;
    if (uid == null) return;
    await _scheduler?.refresh();
    await _loadHistory(uid);
  }

  void _openWaterStatus() {
    final uid = _uid;
    if (uid == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => WaterStatusPage(uid: uid)),
    );
  }

  void _openAiSummary() {
    final uid = _uid;
    if (uid == null) return;
    showAiSummarySheet(context, uid: uid);
  }

  Future<void> _openCamera() async {
    final source = await showCameraSourceSheet(context);
    if (!mounted || source == null) return;
    final page = switch (source) {
      CameraSource.thisPhone => const TankCameraPage(),
      CameraSource.otherPhone => const CloudRemoteCameraPage(),
    };
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Future<void> _refresh() async {
    final uid = _uid;
    if (uid == null) return;
    await _loadHistory(uid);
  }

  @override
  void dispose() {
    _tempSub?.cancel();
    _phSub?.cancel();
    _turbiditySub?.cancel();
    _scheduler?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = TankStatusEvaluator.evaluate(
      temperature: _temperature,
      ph: _ph,
      turbidity: _turbidity,
    );

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppTheme.primary, AppTheme.accent],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Symbols.water_drop,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AquaSmart',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Tank monitor',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.lightText,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _openSettings,
            tooltip: 'Settings',
            style: IconButton.styleFrom(
              backgroundColor: AppTheme.white,
              side: const BorderSide(color: AppTheme.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(
              Symbols.settings,
              color: AppTheme.darkerText,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: AiOrb(onTap: _openAiSummary),
      body: _authLoading
          ? _SkeletonBody()
          : _authError != null
              ? _AuthError(message: _authError!, onRetry: _resolveAuth)
              : RefreshIndicator(
                  color: AppTheme.primary,
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 2, bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_greeting().toUpperCase(),
                                style: AppTheme.label),
                            const SizedBox(height: 3),
                            Text('Your tank today', style: AppTheme.headline),
                          ],
                        ),
                      ),
                      _statusBanner(status),
                      const SizedBox(height: 14),
                      SensorCard(
                        status: status.temperature,
                        hero: true,
                        sparkline: _tempHistory
                            .map((reading) => reading.value)
                            .toList(),
                        onTap: _openWaterStatus,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SensorCard(
                              status: status.ph,
                              onTap: _openWaterStatus,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SensorCard(
                              status: status.turbidity,
                              onTap: _openWaterStatus,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      AppCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryLight,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(
                                    Symbols.videocam,
                                    size: 18,
                                    color: AppTheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Tank camera',
                                        style: AppTheme.title,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Live view with AI fish analysis.',
                                        style: AppTheme.caption,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: _openCamera,
                              icon: const Icon(Symbols.videocam, size: 18),
                              label: const Text('Open live camera'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Text(
                          'Tap the orb for an AI check-in',
                          style: AppTheme.caption.copyWith(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _statusBanner(TankStatus status) {
    final color = StatusVisuals.color(status.level);
    return AppCard(
      onTap: _openWaterStatus,
      color: StatusVisuals.background(status.level),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              StatusVisuals.icon(status.level),
              size: 20,
              color: color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.headline,
                  style: AppTheme.title.copyWith(fontSize: 15, color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  status.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.caption.copyWith(
                    color: AppTheme.darkText,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Symbols.chevron_right,
            size: 14,
            color: color.withValues(alpha: 0.8),
          ),
        ],
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

class _AuthError extends StatelessWidget {
  const _AuthError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: AppTheme.warningLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Symbols.warning,
                  color: AppTheme.warning,
                  size: 28,
                ),
              ),
              const SizedBox(height: 14),
              const Text('Could not open your tank', style: AppTheme.title),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTheme.caption.copyWith(height: 1.4),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(
                    Symbols.refresh,
                    size: 18,
                  ),
                  label: const Text('Retry'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonBody extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _SkeletonBox(height: 18, width: 110),
        const SizedBox(height: 8),
        _SkeletonBox(height: 34, width: 220),
        const SizedBox(height: 18),
        _SkeletonBox(height: 70),
        const SizedBox(height: 14),
        _SkeletonBox(height: 240),
        const SizedBox(height: 12),
        Row(
          children: const [
            Expanded(child: _SkeletonBox(height: 140)),
            SizedBox(width: 12),
            Expanded(child: _SkeletonBox(height: 140)),
          ],
        ),
      ],
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({required this.height, this.width});

  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: AppTheme.notWhite.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }
}
