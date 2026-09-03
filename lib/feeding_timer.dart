import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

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

    if (!mounted) {
      return;
    }

    setState(() {
      _isLoading = false;
    });
  }

  Future<({double? tempC, double? rate})> _tempAndRate() async {
    final uid = _uid;
    if (uid == null) return (tempC: null, rate: null);
    try {
      final snap = await _rtdb.tempCurrent(uid).get();
      final v = snap.value;
      TemperatureReading? current;
      if (v is Map) {
        current = TemperatureReading.fromMap(
          Map<dynamic, dynamic>.from(v),
        );
      }
      final history = await _rtdb.recentTemperatures(uid, limit: 6);
      return (
        tempC: current?.valueC,
        rate: RtdbService.ratePerHour(history),
      );
    } catch (_) {
      return (tempC: null, rate: null);
    }
  }

  Future<void> pickTime() async {
    final uid = _uid;
    if (uid == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in first.')),
      );
      return;
    }
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (!mounted) return;
    if (picked != null) {
      final formatted = picked.format(context);
      String cloudStatus = 'local only';
      try {
        final schedule = await _controller.addScheduleWithHistory(
          time: picked,
          historyEntry: 'saved feeding time: $formatted',
        );
        // Firebase is source of truth: mirror and store key for delete sync.
        try {
          final key = await _rtdb.mirrorSchedule(uid: uid, time: picked);
          await _controller.attachCloudKey(schedule, key);
          cloudStatus = 'synced to Firebase';
        } catch (_) {
          cloudStatus = 'saved locally, cloud sync failed';
        }
        await _loadSavedData();

        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved $formatted ($cloudStatus).'),
          ),
        );
      } catch (error) {
        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save feeding time: $error')),
        );
      }
    }
  }

  Future<void> removeSchedule(int index) async {
    final uid = _uid;
    final schedule = _controller.schedules[index];
    try {
      await _controller.removeScheduleAt(index);
      // Keep cloud in sync so ESP32 stops triggering orphans.
      if (uid != null && schedule.cloudKey != null) {
        try {
          await _rtdb.deleteSchedule(uid: uid, cloudKey: schedule.cloudKey!);
        } catch (_) {}
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Future<void> clearAllSchedules() async {
    final uid = _uid;
    try {
      await _controller.clearSchedules();
      if (uid != null) {
        try {
          await _rtdb.clearSchedules(uid: uid);
        } catch (_) {}
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Clear failed: $e')));
    }
  }

  void startCustomWatcher() {
    final uid = _uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in first.')),
      );
      return;
    }
    _controller.startScheduleWatcher(
      (schedule, message) => _handleFeedTriggered(
        message,
        'schedule ${schedule.time.hour.toString().padLeft(2, '0')}:${schedule.time.minute.toString().padLeft(2, '0')}',
      ),
    );
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Schedule watcher active.')),
    );
  }

  Future<void> _handleFeedTriggered(String message, String source) async {
    final uid = _uid;
    if (uid == null) return;
    // ML gate also applies to scheduled feeds (thesis objective 2).
    final temp = await _tempAndRate();
    final decision = FeedingIntelligence.evaluate(
      temp.tempC,
      deltaPerHour: temp.rate,
    );
    if (!decision.shouldFeed) {
      try {
        await _rtdb.pushAlert(
          uid: uid,
          type: decision.alertType ?? 'feed_skipped',
          message: 'Scheduled feed skipped: ${decision.reason}',
        );
      } catch (_) {}
      if (!mounted) return;
      setState(() {});
      await showFeedAlert('Skipped: ${decision.reason}');
      return;
    }

    await _controller.recordFeedEvent(
      '$source (${decision.reason})',
      portion: decision.portion,
    );
    try {
      await _rtdb.mirrorLog(
        uid: uid,
        source: source,
        portion: decision.portion,
      );
      await _rtdb.sendFeedCommand(
        uid: uid,
        portion: decision.portion,
        requestedBy: 'schedule',
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    await showFeedAlert('$message Portion: ${decision.portion}');
  }

  Future<void> showFeedAlert(String message) {
    if (!mounted) return Future.value();
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Feeding Alert'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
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
      backgroundColor: const Color(0xFFEAF3F8),
      appBar: AppBar(
        title: const Text('Feeding Scheduler'),
        backgroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_loadError != null) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      color: const Color(0xFFFFE5E5),
                      child: Text(
                        'Database error: $_loadError',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                  if (uid == null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      color: const Color(0xFFFFE5E5),
                      child: const Text(
                        'Please sign in to sync schedules with Firebase.',
                        style: TextStyle(color: Colors.red),
                      ),
                    )
                  else
                    StreamBuilder<TemperatureReading?>(
                      stream: _rtdb.temperatureStream(uid),
                      builder: (context, snap) {
                        final decision = FeedingIntelligence.evaluate(
                          snap.data?.valueC,
                        );
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          color: Colors.white,
                          child: Text(
                            'ML suggestion: ${decision.reason}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.blueGrey,
                            ),
                          ),
                        );
                      },
                    ),
                  const Divider(height: 30),
                  const Text(
                    'Custom Feeding Schedule',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: pickTime,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Feeding Time'),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: _controller.isWatching
                        ? null
                        : startCustomWatcher,
                    child: Text(
                      _controller.isWatching
                          ? 'Schedule Active'
                          : 'Activate Schedule',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_controller.schedules.isNotEmpty)
                    TextButton(
                      onPressed: clearAllSchedules,
                      child: const Text('Clear All Schedules'),
                    ),
                  Expanded(
                    child: ListView(
                      children: [
                        ..._controller.schedules.asMap().entries.map((entry) {
                          final schedule = entry.value;
                          return ListTile(
                            leading: const Icon(Icons.schedule),
                            title: Text(schedule.time.format(context)),
                            subtitle: schedule.cloudKey == null
                                ? const Text(
                                    'local only',
                                    style: TextStyle(fontSize: 12),
                                  )
                                : null,
                            trailing: IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () => removeSchedule(entry.key),
                            ),
                          );
                        }),
                        const Divider(height: 30),
                        const Text(
                          'Recent Feed History',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (_controller.recentLogs.isEmpty)
                          const ListTile(
                            title: Text('No feed activity saved yet.'),
                          )
                        else
                          ..._controller.recentLogs.map(
                            (log) => ListTile(
                              leading: const Icon(Icons.history),
                              title: Text(log.source),
                              subtitle: Text(
                                '${log.fedAt.year}-${log.fedAt.month.toString().padLeft(2, '0')}-${log.fedAt.day.toString().padLeft(2, '0')} '
                                '${log.fedAt.hour.toString().padLeft(2, '0')}:${log.fedAt.minute.toString().padLeft(2, '0')}',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
