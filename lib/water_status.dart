import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'models/cloud_models.dart';
import 'models/dashboard_models.dart';
import 'services/feeding_intelligence.dart';
import 'services/rtdb_service.dart';

/// Live water status — modern card layout (template: fitness tracker style).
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
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Row(children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: const Color(0xFFE0F2F1), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.water_drop_rounded, color: Color(0xFF00796B), size: 18)),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Water Status', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), Text('Live from RTDB', style: TextStyle(fontSize: 11, color: AppTheme.lightText, fontWeight: FontWeight.w500))]),
        ]),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: _uid == null
            ? Center(child: AppCard(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Container(padding: const EdgeInsets.all(16), decoration: const BoxDecoration(color: AppTheme.notWhite, shape: BoxShape.circle), child: const Icon(Icons.lock_outline_rounded, color: AppTheme.grey)), const SizedBox(height: 12), const Text('Please sign in', style: AppTheme.title), const SizedBox(height: 6), const Text('Sign in to view live sensor data.', style: AppTheme.caption, textAlign: TextAlign.center)])))
            : StreamBuilder<TemperatureReading?>(
                stream: _rtdb.temperatureStream(_uid!),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator(color: AppTheme.primary));
                  }
                  final temp = snapshot.data;
                  final effectiveTemp = (temp != null && !temp.isStale) ? temp.valueC : null;
                  final decision = FeedingIntelligence.evaluate(effectiveTemp);
                  final isStale = temp?.isStale ?? false;
                  final metrics = <WaterMetricData>[
                    WaterMetricData(label: 'Temperature', value: temp == null ? 'N/A' : '${temp.valueC.toStringAsFixed(1)}°C', icon: Icons.thermostat_rounded),
                    const WaterMetricData(label: 'pH Level', value: 'N/A', icon: Icons.science_outlined),
                    const WaterMetricData(label: 'Turbidity', value: 'N/A', icon: Icons.water_drop_outlined),
                    WaterMetricData(label: 'Water Quality', value: effectiveTemp == null ? 'N/A' : decision.level == FeedingLevel.normal ? 'Good' : 'Check', icon: Icons.verified_outlined),
                  ];
                  return ListView(children: [
                    AppCard(
                      padding: const EdgeInsets.all(14),
                      color: isStale ? const Color(0xFFFFF3E0) : Colors.white,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: isStale ? const Color(0xFFFFE0B2) : const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(20)), child: Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 7, height: 7, decoration: BoxDecoration(color: isStale ? const Color(0xFFEF6C00) : const Color(0xFF43A047), shape: BoxShape.circle)), const SizedBox(width: 6), Text(isStale ? 'STALE' : 'LIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: isStale ? const Color(0xFFEF6C00) : const Color(0xFF2E7D32)))])),
                          const Spacer(),
                          if (temp != null) Text('${temp.updatedAt.month}/${temp.updatedAt.day}  ${temp.updatedAt.hour.toString().padLeft(2, '0')}:${temp.updatedAt.minute.toString().padLeft(2, '0')}', style: AppTheme.caption.copyWith(fontSize: 11)),
                        ]),
                        const SizedBox(height: 10),
                        Text(temp == null ? 'No live data yet.' : isStale ? 'Sensor stale — ML paused until fresh data.' : 'ML: ${decision.reason}', style: AppTheme.body2.copyWith(fontSize: 13, height: 1.35, color: AppTheme.darkText)),
                        if (temp == null) ...[
                          const SizedBox(height: 8),
                          Text('Turn on “Simulate sensor” on the dashboard or connect ESP32.', style: AppTheme.caption.copyWith(fontSize: 11)),
                        ],
                        if (isStale) ...[
                          const SizedBox(height: 8),
                          Text('>2 min since last push. Check ESP32 or mock toggle.', style: AppTheme.caption.copyWith(fontSize: 11, color: const Color(0xFFEF6C00))),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 14),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.18),
                      itemCount: metrics.length,
                      itemBuilder: (c, i) => WaterInfoCard(metric: metrics[i], highlight: i == 0 && temp != null && !isStale, subValue: i == 0 && temp != null ? (isStale ? 'stale' : 'live') : null),
                    ),
                    const SizedBox(height: 14),
                    AppCard(
                      padding: const EdgeInsets.all(14),
                      color: AppTheme.notWhite,
                      child: Row(children: [
                        Container(padding: const EdgeInsets.all(8), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.info_outline_rounded, size: 16, color: AppTheme.grey)),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('pH / Turbidity sensors not yet installed — dashed on thesis chart. Extension ready without code changes.', style: AppTheme.caption)),
                      ]),
                    ),
                  ]);
                },
              ),
      ),
    );
  }
}

class WaterInfoCard extends StatelessWidget {
  const WaterInfoCard({super.key, required this.metric, this.highlight = false, this.subValue});
  final WaterMetricData metric;
  final bool highlight;
  final String? subValue;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.primary : Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: highlight ? Colors.white.withValues(alpha: 0.18) : AppTheme.notWhite, borderRadius: BorderRadius.circular(10)), child: Icon(metric.icon, color: highlight ? Colors.white : AppTheme.grey, size: 18)),
          const Spacer(),
          if (subValue != null)
            Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: highlight ? Colors.white.withValues(alpha: 0.18) : AppTheme.notWhite, borderRadius: BorderRadius.circular(20)), child: Text(subValue!.toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: highlight ? Colors.white : AppTheme.lightText))),
        ]),
        const Spacer(),
        Text(metric.label.toUpperCase(), style: TextStyle(fontFamily: AppTheme.fontName, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.9, color: highlight ? Colors.white.withValues(alpha: 0.8) : AppTheme.lightText)),
        const SizedBox(height: 6),
        Text(metric.value, style: TextStyle(fontFamily: AppTheme.fontName, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: highlight ? Colors.white : AppTheme.darkerText)),
      ]),
    );
  }
}
