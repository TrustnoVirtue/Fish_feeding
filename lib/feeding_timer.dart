import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'controllers/feeding_timer_controller.dart';
import 'models/cloud_models.dart';
import 'services/feeding_intelligence.dart';
import 'services/rtdb_service.dart';

class FeedingTimerPage extends StatefulWidget {
  const FeedingTimerPage({super.key});
  @override
  State<FeedingTimerPage> createState() => _FeedingTimerPageState();
}

class _FeedingTimerPageState extends State<FeedingTimerPage> {
  final FeedingTimerController _controller = FeedingTimerController();
  final RtdbService _rtdb = RtdbService();
  bool _isLoading = true;
  String? _loadError;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _loadSavedData();
  }

  Future<void> _loadSavedData() async {
    try {
      await _controller.initialize();
      _loadError = null;
    } catch (error) {
      _loadError = error.toString();
    }
    if (!mounted) return;
    setState(() => _isLoading = false);
  }

  Future<({double? tempC, double? rate})> _tempAndRate() async {
    final uid = _uid;
    if (uid == null) return (tempC: null, rate: null);
    try {
      final snap = await _rtdb.tempCurrent(uid).get();
      final v = snap.value;
      TemperatureReading? current;
      if (v is Map) current = TemperatureReading.fromMap(Map<dynamic, dynamic>.from(v));
      final history = await _rtdb.recentTemperatures(uid, limit: 6);
      return (tempC: current?.valueC, rate: RtdbService.ratePerHour(history));
    } catch (_) {
      return (tempC: null, rate: null);
    }
  }

  Future<void> pickTime() async {
    final uid = _uid;
    if (uid == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please sign in first.')));
      return;
    }
    final TimeOfDay? picked = await showTimePicker(context: context, initialTime: TimeOfDay.now(), helpText: 'Pick feeding time', hourLabelText: 'Hour', minuteLabelText: 'Min', builder: (c, child) => Theme(data: AppTheme.theme, child: child!));
    if (!mounted) return;
    if (picked != null) {
      final formatted = picked.format(context);
      String cloudStatus = 'local only';
      try {
        final schedule = await _controller.addScheduleWithHistory(time: picked, historyEntry: 'saved feeding time: $formatted');
        try {
          final key = await _rtdb.mirrorSchedule(uid: uid, time: picked);
          await _controller.attachCloudKey(schedule, key);
          cloudStatus = 'synced to Firebase';
        } catch (_) {
          cloudStatus = 'saved locally, cloud sync failed';
        }
        await _loadSavedData();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved $formatted ($cloudStatus).')));
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save feeding time: $error')));
      }
    }
  }

  Future<void> removeSchedule(int index) async {
    final uid = _uid;
    final schedule = _controller.schedules[index];
    try {
      await _controller.removeScheduleAt(index);
      if (uid != null && schedule.cloudKey != null) {
        try { await _rtdb.deleteSchedule(uid: uid, cloudKey: schedule.cloudKey!); } catch (_) {}
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Future<void> clearAllSchedules() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Clear all schedules?', style: AppTheme.title),
        content: const Text('This removes all feeding times. History stays.', style: AppTheme.body2),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), ElevatedButton(onPressed: () => Navigator.pop(c, true), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE53935)), child: const Text('Clear all'))],
      ),
    );
    if (confirmed != true) return;
    final uid = _uid;
    try {
      await _controller.clearSchedules();
      if (uid != null) { try { await _rtdb.clearSchedules(uid: uid); } catch (_) {} }
      if (mounted) setState(() {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Schedules cleared')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Clear failed: $e')));
    }
  }

  void startCustomWatcher() {
    final uid = _uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please sign in first.')));
      return;
    }
    _controller.startScheduleWatcher((schedule, message) => _handleFeedTriggered(message, 'schedule ${schedule.time.hour.toString().padLeft(2, '0')}:${schedule.time.minute.toString().padLeft(2, '0')}'));
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Watching ${_controller.schedules.length} schedule(s) • checks every 30s')));
  }

  Future<void> _handleFeedTriggered(String message, String source) async {
    final uid = _uid;
    if (uid == null) return;
    final temp = await _tempAndRate();
    final decision = FeedingIntelligence.evaluate(temp.tempC, deltaPerHour: temp.rate);
    if (!decision.shouldFeed) {
      try { await _rtdb.pushAlert(uid: uid, type: decision.alertType ?? 'feed_skipped', message: 'Scheduled feed skipped: ${decision.reason}'); } catch (_) {}
      if (!mounted) return;
      setState(() {});
      await showFeedAlert('Skipped: ${decision.reason}');
      return;
    }
    await _controller.recordFeedEvent('$source (${decision.reason})', portion: decision.portion);
    try {
      await _rtdb.mirrorLog(uid: uid, source: source, portion: decision.portion);
      await _rtdb.sendFeedCommand(uid: uid, portion: decision.portion, requestedBy: 'schedule');
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    await showFeedAlert('$message Portion: ${decision.portion}');
  }

  Future<void> showFeedAlert(String message) {
    if (!mounted) return Future.value();
    final isSkip = message.toLowerCase().contains('skip');
    return showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: isSkip ? const Color(0xFFFFF3E0) : AppTheme.primaryLight, shape: BoxShape.circle), child: Icon(isSkip ? Icons.warning_amber_rounded : Icons.pets_rounded, color: isSkip ? const Color(0xFFEF6C00) : AppTheme.primary, size: 26)),
            const SizedBox(height: 14),
            const Text('Feeding Alert', style: AppTheme.title),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: AppTheme.body2.copyWith(color: AppTheme.darkText)),
            const SizedBox(height: 18),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))),
          ]),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uid = _uid;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Row(children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.schedule_rounded, color: AppTheme.primary, size: 18)),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Feeding Scheduler', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), Text('Automate feed times', style: TextStyle(fontSize: 11, color: AppTheme.lightText, fontWeight: FontWeight.w500))]),
        ]),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : RefreshIndicator(
              color: AppTheme.primary,
              onRefresh: _loadSavedData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (_loadError != null)
                    AppCard(
                      color: const Color(0xFFFDECEA),
                      padding: const EdgeInsets.all(14),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFD93025)),
                        const SizedBox(width: 10),
                        Expanded(child: Text('Database error: $_loadError', style: AppTheme.body2.copyWith(color: const Color(0xFFD93025), fontSize: 13))),
                      ]),
                    ),
                  if (_loadError != null) const SizedBox(height: 12),
                  if (uid == null)
                    AppCard(
                      color: const Color(0xFFFFF8E1),
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFFEF6C00))),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Please sign in to sync schedules with Firebase.', style: AppTheme.body2)),
                      ]),
                    )
                  else
                    StreamBuilder<TemperatureReading?>(
                      stream: _rtdb.temperatureStream(uid),
                      builder: (context, snap) {
                        final decision = FeedingIntelligence.evaluate(snap.data?.valueC);
                        final ok = decision.level == FeedingLevel.normal;
                        return AppCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          color: ok ? AppTheme.primaryLight : const Color(0xFFFFF3E0),
                          child: Row(children: [
                            Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: ok ? Colors.white : const Color(0xFFFFE0B2), borderRadius: BorderRadius.circular(9)), child: Icon(ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded, size: 16, color: ok ? AppTheme.primary : const Color(0xFFEF6C00))),
                            const SizedBox(width: 10),
                            Expanded(child: Text('ML suggestion: ${decision.reason}', style: AppTheme.body2.copyWith(fontSize: 12.5, color: AppTheme.darkText))),
                          ]),
                        );
                      },
                    ),
                  const SizedBox(height: 16),
                  // Header
                  Row(children: [
                    const Text('Custom Schedule', style: AppTheme.title),
                    const Spacer(),
                    if (_controller.schedules.isNotEmpty)
                      TextButton.icon(onPressed: clearAllSchedules, icon: const Icon(Icons.delete_sweep_rounded, size: 16), label: const Text('Clear all'), style: TextButton.styleFrom(foregroundColor: const Color(0xFFE53935))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: ElevatedButton.icon(onPressed: pickTime, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add Time'))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _controller.isWatching
                          ? OutlinedButton.icon(onPressed: null, icon: const Icon(Icons.check_circle_rounded, size: 18), label: const Text('Active'))
                          : FilledButton.icon(onPressed: startCustomWatcher, icon: const Icon(Icons.play_arrow_rounded, size: 18), label: const Text('Activate')),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  if (_controller.schedules.isEmpty)
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                      child: Column(children: [
                        Container(padding: const EdgeInsets.all(16), decoration: const BoxDecoration(color: AppTheme.notWhite, shape: BoxShape.circle), child: const Icon(Icons.schedule_outlined, color: AppTheme.grey, size: 24)),
                        const SizedBox(height: 12),
                        const Text('No schedules yet', style: AppTheme.title),
                        const SizedBox(height: 4),
                        const Text('Tap Add Time to automate feeding', style: AppTheme.caption, textAlign: TextAlign.center),
                      ]),
                    )
                  else
                    ..._controller.schedules.asMap().entries.map((entry) {
                      final s = entry.value;
                      return Padding(
                        padding: EdgeInsets.only(bottom: entry.key == _controller.schedules.length - 1 ? 0 : 10),
                        child: AppCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(children: [
                            Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.alarm_rounded, size: 18, color: AppTheme.primary)),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s.time.format(context), style: const TextStyle(fontFamily: AppTheme.fontName, fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.darkerText)),
                              const SizedBox(height: 2),
                              if (s.cloudKey == null)
                                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(6)), child: Text('local only', style: AppTheme.caption.copyWith(fontSize: 10, color: const Color(0xFFEF6C00), fontWeight: FontWeight.w700)))
                              else
                                Row(children: [Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF43A047), shape: BoxShape.circle)), const SizedBox(width: 6), Text('synced • ESP32 will trigger', style: AppTheme.caption.copyWith(fontSize: 11))]),
                            ])),
                            IconButton(
                              onPressed: () => removeSchedule(entry.key),
                              style: IconButton.styleFrom(backgroundColor: const Color(0xFFFDECEA), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFD93025)),
                            ),
                          ]),
                        ),
                      );
                    }),
                  const SizedBox(height: 20),
                  Row(children: [Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.history_rounded, size: 16, color: AppTheme.grey)), const SizedBox(width: 8), const Text('Recent Feed History', style: AppTheme.title), const Spacer(), Text('${_controller.recentLogs.length} logs', style: AppTheme.caption)]),
                  const SizedBox(height: 10),
                  if (_controller.recentLogs.isEmpty)
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                      child: Column(children: [Container(padding: const EdgeInsets.all(14), decoration: const BoxDecoration(color: AppTheme.notWhite, shape: BoxShape.circle), child: const Icon(Icons.history_toggle_off_rounded, color: AppTheme.grey)), const SizedBox(height: 10), const Text('No feed activity yet', style: AppTheme.body2), const SizedBox(height: 4), const Text('Manual and scheduled feeds appear here', style: AppTheme.caption)]),
                    )
                  else
                    ..._controller.recentLogs.map((log) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(children: [
                              Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppTheme.accentLight, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.pets_rounded, size: 16, color: AppTheme.primary)),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(log.source, style: AppTheme.body2.copyWith(fontWeight: FontWeight.w600, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 2),
                                Text('${log.fedAt.year}-${log.fedAt.month.toString().padLeft(2, '0')}-${log.fedAt.day.toString().padLeft(2, '0')}  ${log.fedAt.hour.toString().padLeft(2, '0')}:${log.fedAt.minute.toString().padLeft(2, '0')}', style: AppTheme.caption.copyWith(fontSize: 11)),
                              ])),
                              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: AppTheme.notWhite, borderRadius: BorderRadius.circular(20)), child: Text('${(log.portion * 100).toInt()}%', style: AppTheme.caption.copyWith(fontWeight: FontWeight.w700))),
                            ]),
                          ),
                        )),
                ],
              ),
            ),
    );
  }
}
