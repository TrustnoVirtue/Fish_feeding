import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_theme.dart';
import 'models/cloud_models.dart';
import 'services/rtdb_service.dart';
import 'services/tank_status.dart';
import 'widgets/status_visuals.dart';

/// Live details for temperature, pH and turbidity.
class WaterStatusPage extends StatefulWidget {
  const WaterStatusPage({super.key, required this.uid});

  final String uid;

  @override
  State<WaterStatusPage> createState() => _WaterStatusPageState();
}

class _WaterStatusPageState extends State<WaterStatusPage> {
  final RtdbService _rtdb = RtdbService();

  SensorReading? _temperature;
  SensorReading? _ph;
  SensorReading? _turbidity;
  StreamSubscription<SensorReading?>? _tempSub;
  StreamSubscription<SensorReading?>? _phSub;
  StreamSubscription<SensorReading?>? _turbiditySub;

  @override
  void initState() {
    super.initState();
    final uid = widget.uid;
    _tempSub = _rtdb.temperatureStream(uid).listen((reading) {
      if (mounted) setState(() => _temperature = reading);
    });
    _phSub = _rtdb.phStream(uid).listen((reading) {
      if (mounted) setState(() => _ph = reading);
    });
    _turbiditySub = _rtdb.turbidityStream(uid).listen((reading) {
      if (mounted) setState(() => _turbidity = reading);
    });
  }

  @override
  void dispose() {
    _tempSub?.cancel();
    _phSub?.cancel();
    _turbiditySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = TankStatusEvaluator.evaluate(
      temperature: _temperature,
      ph: _ph,
      turbidity: _turbidity,
    );
    final color = StatusVisuals.color(status.level);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Water quality'),
            Text(
              'Live sensor readings',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.lightText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            color: StatusVisuals.background(status.level),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    StatusVisuals.icon(status.level),
                    color: color,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.headline,
                        style: AppTheme.title.copyWith(
                          fontSize: 15,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status.detail,
                        style: AppTheme.caption.copyWith(
                          color: AppTheme.darkText,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SensorDetail(status: status.temperature),
          const SizedBox(height: 10),
          _SensorDetail(status: status.ph),
          const SizedBox(height: 10),
          _SensorDetail(status: status.turbidity),
          const SizedBox(height: 14),
          AppCard(
            color: AppTheme.notWhite,
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Symbols.info,
                  size: 16,
                  color: AppTheme.grey,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Comfort ranges: temperature '
                    '${TankStatusEvaluator.targetRange(SensorKind.temperature)}, '
                    'pH ${TankStatusEvaluator.targetRange(SensorKind.ph)}, '
                    'turbidity '
                    '${TankStatusEvaluator.targetRange(SensorKind.turbidity)}. '
                    'Missing sensors show N/A until the ESP32 sends data.',
                    style: AppTheme.caption.copyWith(height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorDetail extends StatelessWidget {
  const _SensorDetail({required this.status});

  final SensorStatus status;

  @override
  Widget build(BuildContext context) {
    final color = StatusVisuals.color(status.level);
    final reading = status.reading;
    final value = reading == null ? 'N/A' : status.kind.format(reading.value);
    final unit = status.kind.unit;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: StatusVisuals.background(status.level),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  StatusVisuals.sensorIcon(status.kind),
                  color: color,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(status.kind.label, style: AppTheme.title),
                    Text(
                      'Target ${TankStatusEvaluator.targetRange(status.kind)}',
                      style: AppTheme.caption.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: StatusVisuals.background(status.level),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status.label,
                  style: AppTheme.caption.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 10.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: AppTheme.headline.copyWith(
                  fontSize: 30,
                  height: 1,
                  color: AppTheme.darkerText,
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(unit, style: AppTheme.caption),
                ),
              ],
              const Spacer(),
              Text(
                _updatedText(reading?.updatedAt),
                style: AppTheme.caption.copyWith(fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            status.detail,
            style: AppTheme.caption.copyWith(height: 1.35),
          ),
        ],
      ),
    );
  }

  String _updatedText(DateTime? at) {
    if (at == null) return 'No data';
    final diff = DateTime.now().difference(at);
    if (diff.isNegative) return 'just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}
