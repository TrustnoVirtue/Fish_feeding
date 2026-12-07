# AquaSmart - IoT Fish Tank Monitor (Fish_feeding)

Thesis app: ESP32 sensors + Firebase RTDB + Flutter (Android) + on-device AI.
The app currently monitors **temperature, pH and turbidity**; feeder controls
are a future "Connect to Fish Feeder" section.

## Firebase setup (Android-only)

1. Firebase project: `fish-thesis-562f7`
   RTDB: `https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app`
2. Download `google-services.json` from Firebase Console > Project Settings >
   Android app (`com.example.thesis_app_fish`) and place it at
   `android/app/google-services.json`. It is intentionally untracked - never
   commit it.
3. Enable in the console:
   - Authentication > Sign-in method > **Anonymous** (the app has no login
     screen; it signs in silently on first launch)
   - Realtime Database > Create DB in `asia-southeast1` > locked mode, then set:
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

The anonymous UID is shown/copied from **Settings > Tank ID**. It is stable per
install (clear app data or reinstall creates a new UID and a new empty tank).

## App behavior

- **No login UI.** `AuthService.ensureSignedIn()` reuses the persisted user or
  creates an anonymous one. If Anonymous auth is disabled, a retry screen
  explains how to enable it.
- **Dashboard:** live temperature (with sparkline), pH and turbidity cards, an
  overall tank status, and a bottom-right AI orb.
- **AI orb:** opens a bottom sheet with an on-device Qwen3 0.6B summary of the
  current readings. The model downloads once (345 MB) and runs offline.
- **AI notifications:** choose an interval in Settings. A summary notification
  is generated at that interval **while the app is open**.
- **Background tank alerts:** optional WorkManager check every 15 minutes
  (Android minimum). It is rule-based (no AI inference in the background) and
  only notifies when the status changes.
- **Demo sensors:** Settings toggle writes simulated temperature, pH and
  turbidity to Firebase. Turn it OFF when the ESP32 is live.

## Database schema (RTDB is the source of truth)

Timestamps are millis-epoch INT. Sensor readings are
`{value: DOUBLE, updatedAt: INT millis}`.

```
users/{uid}/                                   # PK = Firebase Auth UID
  sensors/temperature/current                  # one object, overwritten
    value: DOUBLE °C
    updatedAt: INT millis
  sensors/temperature/history/{pushId}         # append, trim to 500
    value: DOUBLE °C
    at: INT millis
  sensors/pH/current                          # pH (capital H, ESP32 contract)
    value: DOUBLE
    updatedAt: INT millis
  sensors/turbidity/current                   # NTU
    value: DOUBLE
    updatedAt: INT millis
  feeder/schedules/{pushId}                    # dormant app UI, ESP32 contract
    hour: INT 0-23
    minute: INT 0-59
    portion: DOUBLE 0.0-1.0
    enabled: BOOL
    createdBy: ENUM app|ml
    createdAt: INT millis
  feeder/logs/{pushId}                         # append, trim to 300
    fedAt: INT millis
    source: ENUM manual|schedule|ml
    portion: DOUBLE 0.0-1.0
  feeder/command                               # transient, ESP32 deletes after poll
    action: feedNow
    portion: DOUBLE 0.0-1.0
    requestedAt: INT millis
    requestedBy: STRING
  alerts/{pushId}                              # append, trim to 100
    type: ENUM temp_low|temp_high|temp_low_warn|temp_high_warn|temp_unstable|feed_skipped|info
    message: STRING
    at: INT millis
    seen: BOOL default false
```

There is no local SQLite mirror anymore. Feeder/alert paths are retained for
the ESP32 contract even though the current app UI is sensors-only.

## Tank status thresholds (`lib/services/tank_status.dart`)

| Sensor | Good | Warning | Critical |
|---|---|---|---|
| Temperature | 24-28 °C | 22-24 / 28-30 °C | <22 / >30 °C |
| pH | 6.5-7.5 | 6.0-6.5 / 7.5-8.0 | <6.0 / >8.0 |
| Turbidity | <5 NTU | 5-10 NTU | >10 NTU |

Readings older than 2 minutes are marked stale. These are freshwater
community defaults and are centralized so they can be tuned per species.

## On-device AI

- `LocalAiService` initializes lazily on first use (not at app startup).
- `SummaryDataCollector` reads temperature history plus current pH/turbidity.
- `SummarySnapshot.toPrompt()` instructs the model to use only the supplied
  numbers and to write Overview / Temperature / pH / Turbidity / Recommended
  actions.
- Covered by `test/summary_snapshot_test.dart` and `test/tank_status_test.dart`.

## ESP32 contract (when hardware is ready)

Replace `UID` with the owner's UID from Settings > Tank ID.

```cpp
// Push every 30s:
PUT /users/UID/sensors/temperature/current.json
  {"value": 27.3, "updatedAt": <millis-epoch>}
POST /users/UID/sensors/temperature/history.json
  {"value": 27.3, "at": <millis-epoch>}

PUT /users/UID/sensors/pH/current.json
  {"value": 7.2, "updatedAt": <millis-epoch>}
PUT /users/UID/sensors/turbidity/current.json
  {"value": 3.4, "updatedAt": <millis-epoch>}

// Feeder (future UI):
// Poll every 5s:
GET /users/UID/feeder/command.json
// {action: feedNow, portion: 1.0, requestedAt: <millis>, ...}
// -> dispense portion fraction, then DELETE the node.
```

## Things to buy / to get

### Sensors (ESP32)

| Qty | Item | Notes |
|---|---|---|
| 1 | **DS18B20** - waterproof temp sensor (OneWire) | 3-wire, 4.7kΩ pullup to 3.3V, GPIO4. Thesis upgrade from NTC; ±0.5°C, -55-125°C. Library: `DallasTemperature`. |
| 1 | **SEN0189 / TSW-10** - turbidity level sensor | Analog 0-4.5V -> **voltage divider 10k+10k -> GPIO35** (ESP32 ADC 3.3V). Curve: `NTU = -1120.4*V²+5742*V-4352`. Calibrate with distilled vs formazin. |
| 1 | **pH-4502C** board + **BNC pH probe** (E-201-C) | Analog Po -> GPIO34 (0-3.0V direct, no divider). 5V supply. 2-point calibration with buffers 6.86/4.00, store `k,b` in NVS. Upgradable to Atlas Scientific I2C if budget allows. |

**Shared:** 5V 2A supply (ESP32 VIN + sensors), common GND, 100nF cap per
analog line, `analogSetAttenuation(ADC_11db)` + median 15 samples. Optional
`ADS1115` I2C ADC for lab accuracy.

Wiring reminder:
```
DS18B20 DQ → GPIO4 (OneWire)  VCC→3.3V  GND→GND
pH-4502C Po → GPIO34  V+→5V  G→GND
SEN0189 A → [10k+10k divider] → GPIO35  V→5V  G→GND
```

### Auto feeding - pick one (IDK yet)

| Option | Mechanism | Driver |
|---|---|---|
| **A. Servo + hopper flap (recommended)** | **SG90 / MG90S** servo rotates 0→90° flap, gravity drops pellets from 3D-printed hopper (500ml bottle + chute) | `ESP32Servo` on `GPIO13` PWM. `portion 1.0 = ~2s open (~2g/40 pellets), 0.6 = 1.2s`. `servo.attach/detach` after close to avoid jitter; power servo from 5V, not 3.3V rail. |
| **B. Commercial auto-feeder hacked** | E.g., Eheim feeder trigger pin hijacked via relay on `GPIO26` | Relay pulse = feed; less thesis novelty but least build time. |

Both use the same Firebase command
`users/{uid}/feeder/command {action:feedNow, portion}` -> ESP32 `GET` every 5s
-> dispense -> `DELETE`.

### Still to wire overall
- ESP32-WROOM-32 (or S3) + breadboard / PCB + waterproof enclosure
- 5V buck + wiring + 3D-printed hopper/flap (if option A)

## Development

```bash
flutter pub get
flutter analyze
flutter test
```

No emulator or device launch is needed for the unit/widget tests. Background
WorkManager behavior and notification permission must be smoke-tested on a
real Android device.
