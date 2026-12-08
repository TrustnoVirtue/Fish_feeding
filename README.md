# AquaSmart

**IoT fish tank monitoring for Android** - live ESP32 sensor data, camera snapshots, and AI tank summaries from an on-device model or Gemini.

[![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Auth%20%2B%20RTDB-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![Android](https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![Latest release](https://img.shields.io/github/v/release/TrustnoVirtue/Fish_feeding?label=latest%20release)](https://github.com/TrustnoVirtue/Fish_feeding/releases/latest)

[Download the latest APK](https://github.com/TrustnoVirtue/Fish_feeding/releases/latest) - demo build, debug-signed, Android 11+.

**Contents:** [Overview](#overview) · [Features](#features) · [Architecture](#architecture) · [Repository layout](#repository-layout) · [Getting started](#getting-started) · [Configuration](#configuration) · [Data model](#data-model) · [Tank status thresholds](#tank-status-thresholds) · [AI pipeline](#ai-pipeline) · [ESP32 integration](#esp32-integration) · [Hardware](#hardware) · [Testing](#testing) · [Security and privacy](#security-and-privacy) · [Troubleshooting](#troubleshooting) · [Roadmap](#roadmap)

## Overview

AquaSmart is a thesis project for monitoring a freshwater aquarium. An ESP32 node publishes temperature, pH and turbidity to Firebase Realtime Database. The Flutter app streams those values into a status dashboard and uses them - plus optional camera indicators - to generate short, actionable summaries.

Summaries run privately on-device with Qwen3 0.6B, or through the Gemini API when the user supplies an API key. The feeder UI is intentionally disabled: feeder and alert database paths remain for the ESP32 contract, but the current release is sensors-only.

## Features

- **Live dashboard** - temperature with sparkline, pH, turbidity, and an overall tank status.
- **Honest status model** - thresholds, stale-reading detection, and `N/A` for missing sensors instead of invented values.
- **AI summaries** - a bottom-sheet tank insight generated from sensor history, current readings, status, and optional camera indicators.
- **Provider switch** - choose On-device Qwen3 0.6B or the Gemini API in Settings. Gemini keys are stored in Android secure storage.
- **Graceful fallback** - if Gemini has no key or the phone is offline, the app uses Qwen when it is installed. Invalid keys and quota errors are reported instead of silently switching.
- **Tank camera** - save an ESP32 JPEG snapshot URL, open the View Tank screen, and refresh every 4 seconds with zoom and offline states.
- **Notifications** - optional AI summary notifications at a chosen interval while the app is open, plus rule-based background tank alerts every 15 minutes.
- **Demo mode** - a Settings toggle writes simulated sensor values to Firebase for development without hardware.
- **No login UI** - the app silently creates or reuses a Firebase anonymous account.
- **First-run setup** - a one-time sheet asks for notification permission and explains that the ESP32 camera uses the local network, not Android camera access.

## Architecture

```mermaid
flowchart LR
  ESP32[ESP32 sensors] --> RTDB[(Firebase RTDB)]
  CAM[ESP32-CAM] -- JPEG snapshot --> APP
  RTDB --> APP[Flutter app]
  APP --> QWEN[Qwen3 0.6B on-device]
  APP -. optional .-> GEMINI[Gemini API]
  APP --> NOTIF[Local notifications]
  WM[WorkManager] --> RTDB
```

| Layer | Responsibility |
| --- | --- |
| Flutter UI | Dashboard, camera screen, AI sheet, settings |
| App services | Anonymous auth, RTDB streams, camera fetch/analysis, AI provider routing, notifications |
| Firebase | Anonymous Authentication and Realtime Database |
| Edge hardware | ESP32 sensor node and ESP32-CAM |
| AI | Qwen3 0.6B (LiteRT-LM, offline) or Gemini API (cloud, user key) |

## Repository layout

```
lib/
  main.dart                     App bootstrap and notification setup
  home_page.dart                Dashboard, sensor cards, AI orb, camera entry
  ai_summary_sheet.dart         AI insight bottom sheet and provider states
  settings_page.dart            AI provider, intervals, camera, demo sensors, Tank ID
  tank_camera_page.dart         Snapshot viewer with 4-second refresh
  water_status.dart             Water-status screen
  app_theme.dart                Colors, typography, shared card styles
  models/
    cloud_models.dart           Sensor readings and dormant feeder/alert models
    rtdb_schema.dart            Realtime Database path constants
  services/
    auth_service.dart           Silent anonymous sign-in
    rtdb_service.dart           Sensor streams, history, persistence
    tank_status.dart            Thresholds, stale detection, status signature
    summary_data.dart           Collects sensor + camera data for the AI
    summary_snapshot.dart       Builds the AI prompt
    ai_prompt.dart              Shared system instruction
    ai_summary_service.dart     Qwen/Gemini selection and fallback
    local_ai_service.dart       Qwen model install and inference
    gemini_service.dart         Gemini REST client (SSE streaming)
    api_key_store.dart          Secure Gemini key storage
    camera_service.dart         ESP32 JPEG fetch and visual indicators
    notification_service.dart   Android channels and local notifications
    notification_scheduler.dart Foreground AI summary timer
    background_tasks.dart       WorkManager threshold alerts
    app_preferences.dart        Non-secret persisted settings
    mock_sensor_service.dart    Demo sensor writer
test/
  tank_status_test.dart
  summary_snapshot_test.dart
  camera_service_test.dart
  gemini_service_test.dart
  ai_summary_service_test.dart
  widget_test.dart
  security_test.dart
  android_config_test.dart
```

## Getting started

### Prerequisites

- Flutter SDK with Dart 3
- Android SDK (the project targets Android 11+, `minSdk 30`)
- A Firebase project with Anonymous Authentication and Realtime Database
- Optional: an ESP32 sensor node and an ESP32-CAM board

### Firebase setup

1. Firebase project: `fish-thesis-562f7`
   - Realtime Database: `https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app`
2. Download `google-services.json` from **Firebase Console > Project Settings > Android app** (`com.example.thesis_app_fish`) and place it at `android/app/google-services.json`. It is intentionally untracked - never commit it.
3. In the Firebase console:
   - Enable **Authentication > Sign-in method > Anonymous**.
   - Create the Realtime Database in `asia-southeast1`, then apply owner-only rules:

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

### Build and run

```bash
flutter pub get
flutter run          # connected Android device or emulator
```

```bash
flutter analyze
flutter test
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

The anonymous UID is shown and copied from **Settings > Tank ID**. It is stable per install; clearing app data or reinstalling creates a new UID and an empty tank.

## Configuration

### AI provider

Open **Settings > AI assistant** and choose one:

| Provider | Requirements | Behavior |
| --- | --- | --- |
| On-device Qwen3 0.6B | One-time 345 MB download | Private, offline after download |
| Gemini API | API key from Google AI Studio, internet | Cloud summary; default model `gemini-3.5-flash-lite`, editable |

The Gemini key is kept in Android secure storage and is never written to the APK, SharedPreferences, logs, or the repository. Use **Test** to verify the key and model ID.

### Tank camera

Flash the Arduino `CameraWebServer` example (ESP32-CAM/OV2640 or an ESP32-S3 camera board), join the same Wi-Fi as the phone, and open `http://<esp32-ip>/capture` in a browser. Paste that URL into **Settings > Tank camera**.

The app uses single JPEG snapshots (not the MJPEG `/stream`), so the stock example works. Cleartext HTTP is enabled because ESP32 snapshot servers are typically plain `http://` on the local network. Use a trusted Wi-Fi network; for remote viewing, use a VPN or upload frames to a TLS endpoint.

### Demo sensors

**Settings > Developer > Demo sensors** writes simulated temperature, pH and turbidity to Firebase. Turn it off when the ESP32 is live.

## Data model

Firebase Realtime Database is the source of truth. Timestamps are millis-epoch integers; sensor readings are `{value: DOUBLE, updatedAt: INT millis}`.

```
users/{uid}/                                   # PK = Firebase Auth UID
  sensors/temperature/current                  # one object, overwritten
    value: DOUBLE °C
    updatedAt: INT millis
  sensors/temperature/history/{pushId}         # append, trim to 500
    value: DOUBLE °C
    at: INT millis
  sensors/pH/current                           # pH (capital H, ESP32 contract)
    value: DOUBLE
    updatedAt: INT millis
  sensors/turbidity/current                    # NTU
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

There is no local SQLite mirror. Feeder and alert paths are retained for the ESP32 contract even though the current app UI is sensors-only.

## Tank status thresholds

Defined in `lib/services/tank_status.dart`.

| Sensor | Good | Warning | Critical |
| --- | --- | --- | --- |
| Temperature | 24-28 °C | 22-24 / 28-30 °C | <22 / >30 °C |
| pH | 6.5-7.5 | 6.0-6.5 / 7.5-8.0 | <6.0 / >8.0 |
| Turbidity | <5 NTU | 5-10 NTU | >10 NTU |

Readings older than 2 minutes are marked stale. These are freshwater community defaults, centralized so they can be tuned per species.

## AI pipeline

1. `SummaryDataCollector` reads temperature history plus current pH and turbidity from RTDB, and fetches a camera snapshot if a URL is configured.
2. `SummarySnapshot.toPrompt()` builds a bounded prompt that includes only supplied numbers, the tank status, and camera indicators or a camera error. It asks for Overview / Temperature / pH / Turbidity / Recommended actions in under 180 words.
3. `AiSummaryService` routes to the selected provider:
   - **Qwen** runs through `LocalAiService` (LiteRT-LM). The runtime initializes lazily on first use, not at app startup.
   - **Gemini** runs through `GeminiService`, which streams SSE tokens into the sheet and uses a non-streaming request for notifications.
4. On a network, timeout, server, or missing-key failure, the service falls back to Qwen if the model is installed. Auth, model-not-found, blocked-prompt, and quota errors are surfaced to the user.

Camera frames are **not** sent to a vision model. `CameraAnalyzer` extracts brightness, contrast, sharpness, RGB means, and green cast from the JPEG; the text model reasons over those indicators. It never claims to identify fish or objects. The same indicators are sent to Gemini as text - the JPEG itself is not uploaded. True image understanding would require a separate multimodal model.

## ESP32 integration

Replace `UID` with the owner's UID from **Settings > Tank ID**.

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

The ESP32 firmware is not part of this repository; this is the contract it must follow.

## Hardware

### Bill of materials

| Qty | Item | Notes |
| --- | --- | --- |
| 1 | **DS18B20** waterproof temperature sensor | 3-wire; 4.7kΩ pullup to 3.3V; GPIO4. ±0.5 °C, -55 to 125 °C. Library: `DallasTemperature`. |
| 1 | **SEN0189 / TSW-10** turbidity sensor | Analog 0-4.5V into a 10k+10k divider -> GPIO35. Curve: `NTU = -1120.4*V² + 5742*V - 4352`. Calibrate with distilled water vs formazin. |
| 1 | **pH-4502C** board + **BNC pH probe** (E-201-C) | Analog Po -> GPIO34 (0-3.0V direct). 5V supply. Two-point calibration with 6.86/4.00 buffers; store `k,b` in NVS. Atlas Scientific I2C is a budget upgrade. |
| 1 | **ESP32-CAM (AI-Thinker) + OV2640** or ESP32-S3 camera board | The plain ESP32-WROOM has no camera interface or PSRAM. Use a CAM board (or a second ESP32). 5V supply, shared GND, keep the antenna clear of metal. Flash `CameraWebServer` and use `/capture`. |

**Shared:** 5V 2A supply (ESP32 VIN + sensors), common ground, 100nF capacitor per analog line, `analogSetAttenuation(ADC_11db)` with a median of 15 samples. Optional ADS1115 I2C ADC for lab accuracy.

### Wiring

```
DS18B20 DQ -> GPIO4 (OneWire)   VCC -> 3.3V   GND -> GND
pH-4502C Po -> GPIO34          V+  -> 5V     G  -> GND
SEN0189 A   -> [10k+10k divider] -> GPIO35  V  -> 5V   G -> GND
Camera: OV2640 ribbon -> ESP32-CAM header (5V + GND; do not hand-wire the DVP bus)
```

### Automatic feeder (planned)

The feeder UI is disabled until the hardware is ready. Two candidate designs:

| Option | Mechanism | Driver |
| --- | --- | --- |
| **A. Servo + hopper flap (recommended)** | SG90/MG90S servo rotates a flap 0-90°; gravity drops pellets from a 3D-printed hopper | `ESP32Servo` on GPIO13 PWM. `portion 1.0` = ~2s open (~2g / ~40 pellets), `0.6` = 1.2s. Detach the servo after closing to avoid jitter; power it from 5V, not the 3.3V rail. |
| **B. Commercial feeder with relay** | Trigger an Eheim-style feeder through a relay on GPIO26 | Relay pulse = feed. Less thesis novelty, but the fastest build. |

Both use `users/{uid}/feeder/command {action: feedNow, portion}` -> ESP32 polls every 5s -> dispense -> delete the node.

## Testing

```bash
flutter analyze
flutter test
```

The suite covers tank thresholds, prompt construction, camera analysis, the Gemini client, provider fallback, first-run permissions, widget states, security checks, and Android manifest configuration - 76 tests as of v2.2.

Host tests do not launch an emulator. Notification permission, WorkManager execution, camera reachability, secure storage, and a live Gemini key must be smoke-tested on a real Android device.

## Security and privacy

- Anonymous Authentication plus owner-only RTDB rules (`auth.uid == $uid`).
- The Gemini API key lives in Android secure storage (`flutter_secure_storage`), excluded from backups. It is never logged or committed.
- Qwen inference stays on the device. Selecting Gemini sends the text prompt (sensor readings and camera indicators) to Google; the camera image is not uploaded.
- Camera snapshots use cleartext HTTP only on the local network. Prefer a trusted Wi-Fi network or a VPN.
- The published APK is a debug-signed demo build, not Play Store-ready.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Sensor cards show `N/A` or stale | ESP32 is publishing, the UID matches **Settings > Tank ID**, and readings are newer than 2 minutes |
| Camera page is offline | Phone and camera share Wi-Fi; `http://<ip>/capture` opens in a browser; URL has no typo |
| Gemini errors | Key saved, **Test** succeeds, model ID is valid, and the free-tier quota is not exhausted |
| AI summary uses Qwen unexpectedly | Expected fallback when Gemini has no key or the phone is offline |
| Background alerts do not arrive | Notification permission granted and battery optimization is not killing WorkManager |
| Build fails on Android SDK versions | The plugin set expects `compileSdk 37` and core-library desugaring, already configured in `android/app/build.gradle.kts` |

## Roadmap

- Re-enable feeder controls and the ESP32 command poll.
- Add a true multimodal model for camera understanding.
- Species-specific threshold profiles.
- Play Store signing and distribution.

---

Built with [Flutter](https://flutter.dev), [Firebase](https://firebase.google.com), [Qwen3](https://qwen.ai) via LiteRT-LM, and the [Gemini API](https://ai.google.dev).
