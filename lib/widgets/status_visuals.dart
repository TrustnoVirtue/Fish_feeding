import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_theme.dart';
import '../models/cloud_models.dart';
import '../services/tank_status.dart';

/// Shared colors and icons so status reads the same everywhere.
class StatusVisuals {
  const StatusVisuals._();

  static Color color(StatusLevel level) => switch (level) {
        StatusLevel.good => AppTheme.success,
        StatusLevel.warning => AppTheme.warning,
        StatusLevel.critical => AppTheme.danger,
        StatusLevel.unknown => AppTheme.lightText,
      };

  static Color background(StatusLevel level) => switch (level) {
        StatusLevel.good => AppTheme.successLight,
        StatusLevel.warning => AppTheme.warningLight,
        StatusLevel.critical => AppTheme.dangerLight,
        StatusLevel.unknown => AppTheme.notWhite,
      };

  static IconData icon(StatusLevel level) => switch (level) {
        StatusLevel.good => Symbols.check_circle,
        StatusLevel.warning => Symbols.warning,
        StatusLevel.critical => Symbols.close,
        StatusLevel.unknown => Symbols.help,
      };

  static IconData sensorIcon(SensorKind kind) => switch (kind) {
        SensorKind.temperature => Symbols.thermostat,
        SensorKind.ph => Symbols.science,
        SensorKind.turbidity => Symbols.water_drop,
      };
}
