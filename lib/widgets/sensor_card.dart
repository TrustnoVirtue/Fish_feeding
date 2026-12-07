import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_theme.dart';
import '../services/tank_status.dart';
import 'status_visuals.dart';

/// Sensor tile. [hero] is the full-width primary card; compact cards are used
/// for the two secondary sensors.
class SensorCard extends StatelessWidget {
  const SensorCard({
    super.key,
    required this.status,
    this.hero = false,
    this.sparkline = const <double>[],
    this.onTap,
  });

  final SensorStatus status;
  final bool hero;
  final List<double> sparkline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = StatusVisuals.color(status.level);
    final reading = status.reading;
    final value = reading == null
        ? 'N/A'
        : status.kind.format(reading.value);
    final unit = status.kind.unit;

    return AppCard(
      onTap: onTap,
      padding: EdgeInsets.all(hero ? 20 : 16),
      child: hero
          ? _hero(context, value, unit, color)
          : _compact(context, value, unit, color),
    );
  }

  Widget _hero(
    BuildContext context,
    String value,
    String unit,
    Color color,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _iconBubble(status, color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(status.kind.label.toUpperCase(),
                      style: AppTheme.label),
                  const SizedBox(height: 2),
                  Text('Primary sensor', style: AppTheme.caption),
                ],
              ),
            ),
            _statusChip(status),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              value,
              style: AppTheme.display1.copyWith(
                fontSize: 44,
                height: 0.95,
                color: AppTheme.darkerText,
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  unit,
                  style: AppTheme.title.copyWith(
                    color: AppTheme.lightText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Text(
          status.detail,
          style: AppTheme.body2.copyWith(
            fontSize: 13,
            color: AppTheme.lightText,
          ),
        ),
        if (sparkline.length >= 2) ...[
          const SizedBox(height: 16),
          Sparkline(values: sparkline, color: color, height: 46),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Icon(Symbols.schedule,
                size: 14, color: AppTheme.lightText),
            const SizedBox(width: 5),
            Text(_updatedText(status.reading?.updatedAt),
                style: AppTheme.caption.copyWith(fontSize: 11.5)),
            const Spacer(),
            if (onTap != null)
              Row(
                children: [
                  Text('Details',
                      style: AppTheme.caption.copyWith(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w600,
                      )),
                  const SizedBox(width: 2),
                  const Icon(Symbols.chevron_right,
                      size: 12, color: AppTheme.primary),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _compact(
    BuildContext context,
    String value,
    String unit,
    Color color,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _iconBubble(status, color, small: true),
            const Spacer(),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(status.kind.label.toUpperCase(), style: AppTheme.label),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headline.copyWith(
                  fontSize: 24,
                  height: 1.0,
                  color: AppTheme.darkerText,
                ),
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 3),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(unit,
                    style: AppTheme.caption.copyWith(fontSize: 11)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          status.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.caption.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _updatedText(status.reading?.updatedAt),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.caption.copyWith(fontSize: 10.5),
        ),
      ],
    );
  }

  Widget _iconBubble(SensorStatus status, Color color, {bool small = false}) {
    final size = small ? 32.0 : 40.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: StatusVisuals.background(status.level),
        borderRadius: BorderRadius.circular(small ? 10 : 12),
      ),
      child: Icon(
        StatusVisuals.sensorIcon(status.kind),
        size: small ? 16 : 19,
        color: color,
      ),
    );
  }

  Widget _statusChip(SensorStatus status) {
    final color = StatusVisuals.color(status.level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: StatusVisuals.background(status.level),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(StatusVisuals.icon(status.level), size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: AppTheme.caption.copyWith(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _updatedText(DateTime? at) {
    if (at == null) return 'Waiting for data';
    final diff = DateTime.now().difference(at);
    if (diff.isNegative) return 'Updated just now';
    if (diff.inSeconds < 60) return 'Updated ${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return 'Updated ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Updated ${diff.inHours}h ago';
    return 'Updated ${diff.inDays}d ago';
  }
}

/// Lightweight temperature sparkline with a soft area fill.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.values,
    required this.color,
    this.height = 44,
  });

  final List<double> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    if (values.length == 1) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2),
        3,
        Paint()..color = color,
      );
      return;
    }

    final min = values.reduce(math.min);
    final max = values.reduce(math.max);
    final range = (max - min).abs() < 0.001 ? 1.0 : max - min;
    final dx = size.width / (values.length - 1);

    Offset point(int i) {
      final normalized = (values[i] - min) / range;
      return Offset(i * dx, size.height - normalized * size.height);
    }

    final line = Path()..moveTo(0, point(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p = point(i);
      line.lineTo(p.dx, p.dy);
    }

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.22),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values || old.color != color;
}
