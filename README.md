# AquaSmart

**IoT fish tank monitoring for Android** - live ESP32 sensor data, a live phone-camera view with Gemini fish analysis, and AI tank summaries from an on-device model or Gemini.

[![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Auth%20%2B%20RTDB-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![Android](https://img.shields.io/badge/Android-11%2B-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![Latest release](https://img.shields.io/github/v/release/TrustnoVirtue/Fish_feeding?label=latest%20release)](https://github.com/TrustnoVirtue/Fish_feeding/releases/latest)

[Download the latest APK](https://github.com/TrustnoVirtue/Fish_feeding/releases/latest) - demo build, debug-signed, Android 11+.

**Contents:** [Overview](#overview) · [Features](#features) · [Architecture](#architecture) · [Repository layout](#repository-layout) · [Getting started](#getting-started) · [Configuration](#configuration) · [Data model](#data-model) · [Tank status thresholds](#tank-status-thresholds) · [AI pipeline](#ai-pipeline) · [ESP32 integration](#esp32-integration) · [Hardware](#hardware) · [Testing](#testing) · [Security and privacy](#security-and-privacy) · [Troubleshooting](#troubleshooting) · [Roadmap](#roadmap)

## Overview

AquaSmart is a thesis project for monitoring a freshwater aquarium. An ESP32 node publishes temperature, pH and turbidity to Firebase Realtime Database. The Flutter app streams those values into a status dashboard and uses them - plus the last Gemini fish analysis - to generate short, actionable summaries.

Sensor summaries run privately on-device with Qwen3 0.6B, or through the Gemini API when the user supplies an API key. Fish analysis uses Gemini multimodal on one frame at a time and requires a Gemini key. The feeder UI is intentionally disabled: feeder and alert database paths remain for the ESP32 contract, but the current release is sensors-only.

## Features

- **Live dashboard** - temperature with sparkline, pH, turbidity, and an overall tank status.
- **Honest status model** - thresholds, stale-reading detection, and `N/A` for missing sensors instead of invented values.
- **AI summaries** - a bottom-sheet tank insight generated from sensor history, current readings, status, and the last fish analysis when available.
- **Provider switch** - choose On-device Qwen3 0.6B or the Gemini API in Settings. Gemini keys are stored in Android secure storage.
- **Graceful fallback** - if Gemini has no key or the phone is offline, the app uses Qwen when it is installed. Invalid keys and quota errors are reported instead of silently switching.
- **Live tank camera** - a full-screen, high-resolution phone-camera preview with **Analyze fish**, **Take photo**, and **Gallery** overlays. The preview keeps its aspect ratio without stretching. Gemini looks at one camera frame on request and reports visible fish, behaviour, health signs and water clarity; **Gallery** analyzes a photo you already have, and **Take photo** saves a still to your gallery without uploading it. Local live video is never recorded or uploaded.
- **Remote camera view** - **Open live camera** also offers **Remote camera**. AquaSmart creates a private camera key; paste the setup code once into AquaCam, then tap **Start livestream**. AquaSmart connects automatically through a Firebase signaling room, with remote photo saving and the same Gemini fish analysis. A same-Wi-Fi QR path remains as a fallback.
- **Notifications** - optional AI summary notifications at a chosen interval while the app is open, plus rule-based background tank alerts every 15 minutes.
- **Demo mode** - a Settings toggle writes simulated sensor values to Firebase for development without hardware.
- **No login UI** - the app silently creates or reuses a Firebase anonymous account.
- **First-run setup** - a one-time sheet asks for notification permission and explains that a single camera frame is sent to Gemini only when you tap Analyze fish.

## Architecture

```mermaid
flowchart LR
  ESP32[ESP32 sensors] --> RTDB[(Firebase RTDB)]
  PHONE[Live phone camera] --> APP[Flutter app]
  RTDB --> APP
  APP --> QWEN[Qwen3 0.6B on-device]
  APP -. summary text .-> GEMINI[Gemini API]
  APP -. one analyzed frame .-> GEMINI
  APP --> NOTIF[Local notifications]
  WM[WorkManager] --> RTDB
```

| Layer | Responsibility |
| --- | --- |
| Flutter UI | Dashboard, live and remote camera, AI sheet, settings |
| App services | Anonymous auth, RTDB streams, live-camera photos and frame analysis, remote camera pairing/viewing, AI provider routing, notifications |
| Firebase | Anonymous Authentication and Realtime Database |
| Edge hardware | ESP32 sensor node |
| AI | Qwen3 0.6B (LiteRT-LM, offline summaries) or Gemini API (cloud summaries and multimodal fish analysis) |

## Repository layout

```
lib/
  main.dart                     App bootstrap and notification setup
  home_page.dart                Dashboard, sensor cards, AI orb, camera entry
  ai_summary_sheet.dart         AI insight bottom sheet and provider states
  settings_page.dart            AI provider, intervals, demo sensors, Tank ID
  tank_camera_page.dart         Live camera preview, photos and Gemini fish analysis
  camera_source_sheet.dart      Chooser for this phone or a remote camera
  remote_camera/
    pairing_payload.dart        QR pairing address and token
    signal_message.dart         WebRTC offer/answer signaling
    ice.dart                    Peer configuration, STUN and ICE gathering
    captured_frame.dart         Captured image format detection
    remote_frame.dart           Captures a frame from the remote video track
    remote_camera_scan_page.dart Scans the camera phone's pairing QR
    remote_camera_page.dart     Same-Wi-Fi remote live view, photos and analysis
    cloud_remote_camera_page.dart Firebase-discovered remote view, photos and analysis
    cloud/
      camera_access.dart       Tank ID + camera key room derivation
      camera_key_store.dart    Secure camera-key storage
      cloud_camera_room.dart   Firebase active session and WebRTC signaling
  water_status.dart             Water-status screen
  app_theme.dart                Colors, typography, shared card styles
  models/
    cloud_models.dart           Sensor readings and dormant feeder/alert models
    fish_analysis.dart          Persisted camera analysis text and timestamp
    rtdb_schema.dart            Realtime Database path constants
  services/
    auth_service.dart           Silent anonymous sign-in
    rtdb_service.dart           Sensor streams, history, persistence
    tank_status.dart            Thresholds, stale detection, status signature
    summary_data.dart           Collects sensor + last fish-analysis data for the AI
    summary_snapshot.dart       Builds the AI prompt
    ai_prompt.dart              Shared system instruction
    ai_summary_service.dart     Qwen/Gemini selection and fallback
    local_ai_service.dart       Qwen model install and inference
    gemini_service.dart         Gemini REST client (text and inline image)
    api_key_store.dart          Secure Gemini key storage
    live_camera_service.dart    Camera preview, lifecycle and frame capture
    gallery_picker.dart         Picks an existing photo for Gemini analysis
    photo_library.dart          Saves still photos to the phone gallery
    fish_analysis_service.dart  Fish prompt and Gemini multimodal call
    notification_service.dart   Android channels and local notifications
    notification_scheduler.dart Foreground AI summary timer
    background_tasks.dart       WorkManager threshold alerts
    app_preferences.dart        Non-secret persisted settings
    mock_sensor_service.dart    Demo sensor writer
test/
  tank_status_test.dart
  summary_snapshot_test.dart
  fish_analysis_service_test.dart
  gemini_service_test.dart
  ai_summary_service_test.dart
  remote_camera_test.dart
  widget_test.dart
  security_test.dart
  android_config_test.dart
```

## Getting started

### Prerequisites

- Flutter SDK with Dart 3
- Android SDK (the project targets Android 11+, `minSdk 30`)
- A Firebase project with Anonymous Authentication and Realtime Database
- A Gemini API key for fish analysis
- Optional: an ESP32 sensor node

### Firebase setup

1. Firebase project: `fish-thesis-562f7`
   - Realtime Database: `https://fish-thesis-562f7-default-rtdb.asia-southeast1.firebasedatabase.app`
2. Download `google-services.json` from **Firebase Console > Project Settings > Android app** (`com.example.thesis_app_fish`) and place it at `android/app/google-services.json`. It is intentionally untracked - never commit it.
3. In the Firebase console:
   - Enable **Authentication > Sign-in method > Anonymous**.
   - Create the Realtime Database in `asia-southeast1`, then apply owner-only rules for tank data plus the camera-room rules below:

```json
{
  "rules": {
    "users": {
      "$uid": {
        ".read": "auth != null && auth.uid == $uid",
        ".write": "auth != null && auth.uid == $uid"
      }
    },
    "cameraRooms": {
      "$roomId": {
        ".read": "auth != null",
        ".write": "auth != null",
        "active": {
          ".validate": "!newData.exists() || newData.hasChildren(['sessionId', 'hostId', 'hostName', 'startedAt', 'heartbeatAt'])",
          "sessionId": { ".validate": "newData.isString() && newData.val().length <= 64" },
          "hostId": { ".validate": "newData.isString() && newData.val().length <= 64" },
          "hostName": { ".validate": "newData.isString() && newData.val().length <= 80" },
          "startedAt": { ".validate": "newData.isNumber()" },
          "heartbeatAt": { ".validate": "newData.isNumber()" },
          "offer": { ".validate": "newData.isString() && newData.val().length <= 200000" },
          "answer": { ".validate": "newData.isString() && newData.val().length <= 200000" },
          "$other": { ".validate": false }
        },
        "$other": { ".validate": false }
      }
    }
  }
}
```

The camera room ID is derived from the Tank ID and camera key, and is never stored in plain text. Treat the camera key like a password: anyone with both values can view or override the stream. Only WebRTC signaling metadata is stored in Firebase; video is not.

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

Tap **Open live camera** on the dashboard. A sheet asks whether to use **This phone** or **Remote camera**. This phone opens the full-screen, high-resolution live preview from the back camera, with a translucent top bar and controls over the bottom of the frame. The preview is scaled to cover the screen while preserving the camera's aspect ratio, so video is cropped rather than stretched. Tap **Analyze fish** to capture one JPEG frame and send it to Gemini. The result opens in a bottom sheet listing visible fish, behaviour and health signs, water clarity, and suggested actions. Species are reported only when distinctive, and the model must state when the frame is unclear.

Remote camera opens the cloud viewer. On first use, create a camera key and copy the setup code into AquaCam on the camera phone. Tap **Start livestream** there. If another camera session is already active, AquaCam asks whether to override it or cancel. AquaSmart discovers the active session and connects automatically over WebRTC; Firebase RTDB carries only session state and SDP/ICE signaling. STUN is configured by default; if the two networks cannot connect directly, add TURN relay credentials in the camera setup sheet before copying the setup code. The same-Wi-Fi QR option remains available inside the camera setup.

Tap **Gallery** to pick an existing photo from the phone gallery and send that image to Gemini for the same analysis. Cancel the picker to return to the live preview. Tap **Take photo** to save a still to the phone gallery without calling Gemini. Photos are named `aquasmart_<timestamp>` and can be used as normal gallery pictures.

Fish analysis needs a Gemini API key. The local live preview stays on the phone; only a frame or gallery photo you analyze is uploaded to Gemini. For the remote view, live video is exchanged directly between the two phones on the local network and is not sent to Gemini or recorded. Photos you take stay on the phone and are never uploaded. The last analysis text is stored locally so sensor summaries can reference it.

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

1. `SummaryDataCollector` reads temperature history plus current pH and turbidity from RTDB, and loads the last fish analysis stored on the phone.
2. `SummarySnapshot.toPrompt()` builds a bounded prompt that includes only supplied numbers, the tank status, and the last fish analysis with its age. It asks for Overview / Temperature / pH / Turbidity / Recommended actions in under 180 words.
3. `AiSummaryService` routes to the selected provider:
   - **Qwen** runs through `LocalAiService` (LiteRT-LM). The runtime initializes lazily on first use, not at app startup.
   - **Gemini** runs through `GeminiService`, which streams SSE tokens into the sheet and uses a non-streaming request for notifications.
4. On a network, timeout, server, or missing-key failure, the service falls back to Qwen if the model is installed. Auth, model-not-found, blocked-prompt, and quota errors are surfaced to the user.

### Fish analysis

Tapping **Analyze fish** grabs one frame from the live camera and calls Gemini multimodal with `inline_data`. The prompt asks for visible fish count and description, behaviour and visible health signs, water/environment clues, and at most three actions. It explicitly forbids inventing fish or diagnosing disease. The result is shown on the camera page and persisted as the last fish analysis for summaries. **Take photo** captures a full still to the gallery and does not call Gemini.

Qwen is text-only and cannot inspect frames. Without a Gemini key, the app shows the live preview and points to Settings; it does not pretend to identify fish. Frame analysis is on demand, not continuous, to limit quota use. The live video is never streamed to Gemini.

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

**Shared:** 5V 2A supply (ESP32 VIN + sensors), common ground, 100nF capacitor per analog line, `analogSetAttenuation(ADC_11db)` with a median of 15 samples. Optional ADS1115 I2C ADC for lab accuracy.

### Wiring

```
DS18B20 DQ -> GPIO4 (OneWire)   VCC -> 3.3V   GND -> GND
pH-4502C Po -> GPIO34          V+  -> 5V     G  -> GND
SEN0189 A   -> [10k+10k divider] -> GPIO35  V  -> 5V   G -> GND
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

The suite covers tank thresholds, prompt construction, fish analysis, photo capture and gallery picking, remote pairing, camera-key derivation and signaling, the Gemini client, provider fallback, first-run permissions, widget states, security checks, and Android manifest configuration - 90 tests.

Host tests do not launch an emulator. Notification permission, WorkManager execution, live camera preview, gallery picking and saving, remote camera pairing and video, Gemini fish analysis, secure storage, and a live API key must be smoke-tested on a real Android device.

## Security and privacy

- Anonymous Authentication plus owner-only RTDB rules (`auth.uid == $uid`).
- The Gemini API key lives in Android secure storage (`flutter_secure_storage`), excluded from backups. It is never logged or committed.
- Qwen inference stays on the device. Gemini summaries send text (sensor readings and the last fish analysis) to Google. Tapping **Analyze fish** sends one camera frame to Gemini, and **Gallery** sends only the photo you choose; the live video is never uploaded.
- The remote camera uses WebRTC with STUN and optional TURN. Firebase RTDB carries only the active-session record and SDP/ICE signaling inside a room derived from the Tank ID + camera key; Firebase does not carry or store the video. The camera key is a bearer secret: anyone with both values can view or override the stream.
- **Take photo** writes the still to your gallery on the phone and does not upload it. Only the fish-analysis text and timestamp are persisted by the app; camera frames are not otherwise stored, and no video is recorded.
- The published APK is a debug-signed demo build, not Play Store-ready.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Sensor cards show `N/A` or stale | ESP32 is publishing, the UID matches **Settings > Tank ID**, and readings are newer than 2 minutes |
| Camera does not open | Grant camera permission in Android Settings, close other camera apps, and retry |
| Remote camera will not connect | Both phones online, AquaCam showing **Start livestream**, the Tank ID + camera key match on both apps, and the `cameraRooms` rules are applied |
| Remote video never appears | Connect the phones to networks that allow direct WebRTC, or add TURN relay credentials in the camera setup |
| Firebase says permission denied | Add the `cameraRooms` rules shown under Getting started |
| Pairing QR is not recognized | Scan the QR from AquaCam's same-Wi-Fi host screen, not an unrelated QR code |
| Photo is not in the gallery | Grant photo-library access on iOS, check free storage, and confirm the save confirmation appears |
| Fish analysis says no Gemini key | Add a key in Settings; camera summaries require Gemini multimodal |
| Gemini errors | Key saved, **Test** succeeds, model ID is valid, and the free-tier quota is not exhausted |
| AI summary uses Qwen unexpectedly | Expected fallback when Gemini has no key or the phone is offline |
| Background alerts do not arrive | Notification permission granted and battery optimization is not killing WorkManager |
| Build fails on Android SDK versions | The plugin set expects `compileSdk 37` and core-library desugaring, already configured in `android/app/build.gradle.kts` |

## Roadmap

- Re-enable feeder controls and the ESP32 command poll.
- Add optional continuous frame sampling with a clear cost/pause control.
- Species-specific threshold profiles.
- Play Store signing and distribution.

---

Built with [Flutter](https://flutter.dev), [Firebase](https://firebase.google.com), [Qwen3](https://qwen.ai) via LiteRT-LM, and the [Gemini API](https://ai.google.dev).
