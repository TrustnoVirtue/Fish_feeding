import 'package:flutter/material.dart';

import 'controllers/feeding_timer_controller.dart';

class FeedingTimerPage extends StatefulWidget {
  const FeedingTimerPage({super.key});

  @override
  State<FeedingTimerPage> createState() => _FeedingTimerPageState();
}

class _FeedingTimerPageState extends State<FeedingTimerPage> {
  final FeedingTimerController _controller = FeedingTimerController();
  bool _isLoading = true;
  String? _loadError;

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

  Future<void> pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (picked != null) {
      try {
        await _controller.addScheduleWithHistory(
          time: picked,
          historyEntry: 'saved feeding time: ${picked.format(context)}',
        );
        await _loadSavedData();

        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved feeding time ${picked.format(context)} to local history.',
            ),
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
    await _controller.removeScheduleAt(index);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> clearAllSchedules() async {
    await _controller.clearSchedules();
    if (mounted) {
      setState(() {});
    }
  }

  void startCustomWatcher() {
    _controller.startScheduleWatcher(
      (schedule, message) => _handleFeedTriggered(
        message,
        'saved schedule: ${schedule.time.format(context)}',
      ),
    );
    setState(() {});
  }

  Future<void> _handleFeedTriggered(String message, String source) async {
    await _controller.recordFeedEvent(source);
    if (mounted) {
      setState(() {});
    }
    await showFeedAlert(message);
  }

  Future<void> showFeedAlert(String message) {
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
                    onPressed: startCustomWatcher,
                    child: const Text('Activate Schedule'),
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
