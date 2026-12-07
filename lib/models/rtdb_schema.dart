/// RTDB schema notes for the AquaSmart thesis build.
///
/// Decisions:
/// 1. Single tank per owner: all paths under `users/{uid}/...` (one tank per
///    Firebase user). The app signs in silently and anonymously; the ESP32
///    uses the same UID (shown in Settings > Tank ID).
/// 2. RTDB timestamps are millis-epoch INT everywhere
///    (`updatedAt`, `at`, `createdAt`, `requestedAt`, `fedAt`).
/// 3. The app UI is sensors-only: temperature, pH and turbidity. Feeder and
///    alert paths remain documented for the ESP32 contract but have no UI.
/// 4. Sensor readings are `{value: DOUBLE, updatedAt: INT millis}` under
///    `sensors/{temperature|pH|turbidity}/current`. Only temperature keeps a
///    history list today.
///
/// Retention (auto-trim, best-effort): temperature history 500, logs 300,
/// alerts 100. Rules: `auth.uid == $uid`, region asia-southeast1.
///
/// Canonical RTDB tree:
/// ```
/// users/{uid}/
///   sensors/temperature/current {value: DOUBLE °C, updatedAt: INT millis}
///   sensors/temperature/history/{pushId} {value: DOUBLE, at: INT millis}
///   sensors/pH/current {value: DOUBLE, updatedAt: INT millis}
///   sensors/turbidity/current {value: DOUBLE NTU, updatedAt: INT millis}
///   feeder/schedules/{pushId} {hour: 0-23, minute: 0-59, portion: 0.0-1.0,
///     enabled: BOOL, createdBy: ENUM, createdAt: INT millis}
///   feeder/logs/{pushId} {fedAt: INT millis, source: ENUM, portion: 0.0-1.0}
///   feeder/command {action: feedNow, portion: 0.0-1.0,
///     requestedAt: INT millis, requestedBy: STRING}
///   alerts/{pushId} {type: ENUM, message: STRING, at: INT millis, seen: BOOL}
/// ```
library;

/// RTDB field names (keys) - single source to avoid drift.
class RtdbFields {
  const RtdbFields._();

  static const value = 'value';
  static const updatedAt = 'updatedAt';
  static const at = 'at';
  static const hour = 'hour';
  static const minute = 'minute';
  static const portion = 'portion';
  static const enabled = 'enabled';
  static const createdBy = 'createdBy';
  static const createdAt = 'createdAt';
  static const fedAt = 'fedAt';
  static const source = 'source';
  static const action = 'action';
  static const requestedAt = 'requestedAt';
  static const requestedBy = 'requestedBy';
  static const type = 'type';
  static const message = 'message';
  static const seen = 'seen';
}

/// Creators of a schedule.
class ScheduleCreatedBy {
  const ScheduleCreatedBy._();
  static const app = 'app';
  static const ml = 'ml';
  static const values = <String>[app, ml];
}

/// Origin of a feed log row.
class FeedSource {
  const FeedSource._();
  static const manual = 'manual';
  static const schedule = 'schedule';
  static const ml = 'ml';
  static const values = <String>[manual, schedule, ml];
}

/// Alert types (legend for chart).
class AlertType {
  const AlertType._();
  static const tempLow = 'temp_low';
  static const tempHigh = 'temp_high';
  static const tempLowWarn = 'temp_low_warn';
  static const tempHighWarn = 'temp_high_warn';
  static const tempUnstable = 'temp_unstable';
  static const feedSkipped = 'feed_skipped';
  static const info = 'info';
  static const values = <String>[
    tempLow,
    tempHigh,
    tempLowWarn,
    tempHighWarn,
    tempUnstable,
    feedSkipped,
    info,
  ];
}

/// Retention caps (chart annotation).
class Retention {
  const Retention._();
  static const tempHistory = 500;
  static const logs = 300;
  static const alerts = 100;
}
