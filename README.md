# AquaSmart — IoT Fish Feeding & Monitoring (Fish_feeding)

Thesis app: ESP32 + temperature-driven feeding + Firebase RTDB + Flutter (Android).

## Firebase setup (Android-only)

1. Firebase project: `fish-thesis-562f7`
   RTDB: `https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app`
2. Download `google-services.json` from Firebase Console > Project Settings > Android app
   (`com.example.thesis_app_fish`) and place at `android/app/google-services.json`.
   It is intentionally untracked — never commit it. Share securely.
3. Enable in console:
   - Authentication > Sign-in method > Email/Password (+ Anonymous for quick demo)
   - Realtime Database > Create DB in `asia-southeast1` > Start in locked mode, then set rules:
```json
{
  "rules": {
    "users": {
      "$uid": {
        ".read": "auth != null && auth.uid == $uid",
        ".write": "auth != null && auth.uid == $uid"
      }
    }
  }
}
```
4. `flutter pub get && flutter run` on Android.

## Database schema — FROZEN for chart (see `lib/models/rtdb_schema.dart`)

Locked decisions:
1. **Single tank per user:** all paths under `users/{uid}/...`. `uid` = Firebase Auth UID. No `deviceId` (ESP32 + mock share the uid path).
2. **RTDB timestamps = millis-epoch INT** (`updatedAt`, `at`, `createdAt`, `requestedAt`, `fedAt`). SQLite mirror keeps ISO-8601 TEXT for `fed_at`.
3. **Portion = fraction** of normal (1.0 = 100%, 0.6 = reduced, 0.0 = skip). Stored in RTDB schedules/logs/command AND SQLite `feed_logs.portion`.
4. **pH / turbidity / quality = RESERVED** (dashed on chart): UI shows N/A, only `sensors/temperature/*` stored. Extension point, no code change needed.

### RTDB (source of truth, app + ESP32 shared)

```
users/{uid}/                                   # PK = Auth UID
  sensors/temperature/current                  # one object, overwritten
    value: DOUBLE °C (key "value")
    updatedAt: INT millis
  sensors/temperature/history/{pushId}         # append, trim to 500
    value: DOUBLE °C
    at: INT millis
  [reserved, dashed: sensors/pH/current, sensors/turbidity/current]
  feeder/schedules/{pushId}                    # append, key saved to SQLite cloud_key
    hour: INT 0-23
    minute: INT 0-59
    portion: DOUBLE 0.0-1.0
    enabled: BOOL (always true today)
    createdBy: ENUM app|ml
    createdAt: INT millis
  feeder/logs/{pushId}                         # append, trim to 300
    fedAt: INT millis
    source: ENUM manual|schedule|ml (free-text today, freeze on chart)
    portion: DOUBLE 0.0-1.0
  feeder/command                               # transient, overwritten, ESP32 deletes after poll
    action: feedNow
    portion: DOUBLE 0.0-1.0
    requestedAt: INT millis
    requestedBy: STRING (email|app|schedule)
  alerts/{pushId}                              # append, trim to 100
    type: ENUM temp_low|temp_high|temp_low_warn|temp_high_warn|temp_unstable|feed_skipped|info
    message: STRING
    at: INT millis
    seen: BOOL default false
```

### SQLite mirror (offline cache, `fish_tank_temp.db` v3)

```
feeding_schedules(id PK AUTOINCREMENT, hour INT, minute INT, cloud_key TEXT NULL -> RTDB key)
feed_logs(id PK AUTOINCREMENT, fed_at TEXT ISO-8601, source TEXT, portion REAL DEFAULT 1.0, cap 200 newest)
```

App behavior (Firebase is source of truth, SQLite is offline mirror):
- Login via `lib/login_page.dart` (`AuthService`), gated by `AuthGate`. Actions block when signed out (no `users/local` writes).
- Dashboard shows live temp + ML reason; stale (>2 min) is labeled and NOT fed to ML. `Feed Now` evaluates temp + rate, saves locally with portion, mirrors to RTDB, sends `feeder/command`; local vs cloud failures reported separately.
- Scheduler mirrors new schedules to RTDB with key stored locally (`cloud_key`); delete/clear removes both sides so ESP32 stops. Watcher dedupes per minute, ML-gates auto-feeds.
- Water Status page streams live temp.
- Toggle "Simulate sensor" warns if real ESP32 is live, writes mock temps until hardware takes over.
- Caps: 200 local feed logs, 500 RTDB temp history, 300 logs, 100 alerts (auto-trim).

## On-device feeding intelligence (`lib/services/feeding_intelligence.dart`)

| Temp °C | Decision |
|---|---|
| 24–28 | normal, portion 1.0 |
| 22–24 / 28–30 | reduced, 0.6 + warn alert |
| <22 / >30 | skip + `temp_low/high` alert |
| <20 / >32 | skip, critical |
| Δ>2°C/hr | hold + `temp_unstable` |
| no data / stale | default 1.0 (fail-open), ML paused label |

Covered by `test/feeding_intelligence_test.dart` (`flutter test`).

## ESP32 contract (when hardware ready)

Assumes Firebase-ESP32 library + NTP. Replace `UID` with the owner's `auth.uid`
(print it in app or hardcode for single-owner demo):

```cpp
// Poll every 5s:
GET /users/UID/feeder/command.json
// {action: feedNow, portion: 1.0, requestedAt: <millis>, ...} -> dispense portion fraction, then DELETE the node.

// Push every 30s:
PUT /users/UID/sensors/temperature/current.json
  {"value": 27.3, "updatedAt": <millis-epoch>}
POST /users/UID/sensors/temperature/history.json
  {"value": 27.3, "at": <millis-epoch>}
```

Turn OFF app "Simulate sensor" once ESP32 pushes. History enables thesis
evaluation: portion accuracy (logs.portion), temp reliability (staleness %),
remote access (two phones same login sync <2s).
