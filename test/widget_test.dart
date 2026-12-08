import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thesis_app_fish/ai_summary_sheet.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/ai_summary_service.dart';
import 'package:thesis_app_fish/services/api_key_store.dart';
import 'package:thesis_app_fish/services/camera_service.dart';
import 'package:thesis_app_fish/services/gemini_service.dart';
import 'package:thesis_app_fish/settings_page.dart';
import 'package:thesis_app_fish/services/tank_status.dart';
import 'package:thesis_app_fish/tank_camera_page.dart';
import 'package:thesis_app_fish/widgets/ai_orb.dart';
import 'package:thesis_app_fish/widgets/sensor_card.dart';

class _MemoryKeyStore implements ApiKeyStore {
  String? key;

  @override
  Future<String?> readGeminiKey() async => key;

  @override
  Future<void> writeGeminiKey(String value) async => key = value;

  @override
  Future<void> deleteGeminiKey() async => key = null;
}

class _FakeCameraService extends CameraService {
  _FakeCameraService({required this.bytes, required this.features});

  final Uint8List bytes;
  final CameraFeatures features;

  @override
  Future<CameraSnapshot> fetch(
    String url, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    return CameraSnapshot(bytes: bytes, features: features);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  SensorStatus temperatureStatus({double value = 26.5}) {
    return TankStatusEvaluator.evaluate(
      temperature: SensorReading(value: value, updatedAt: DateTime.now()),
    ).temperature;
  }

  testWidgets('hero sensor card shows value, unit and status', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SensorCard(
              status: temperatureStatus(),
              hero: true,
              sparkline: const [25.0, 26.0, 27.0],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('26.5'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
    expect(find.text('Optimal'), findsOneWidget);
    expect(find.text('TEMPERATURE'), findsOneWidget);
  });

  testWidgets('missing sensor is shown honestly', (tester) async {
    final status = TankStatusEvaluator.evaluate(
      temperature: SensorReading(value: 26.5, updatedAt: DateTime.now()),
    ).ph;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(body: SensorCard(status: status)),
      ),
    );
    await tester.pump();

    expect(find.text('N/A'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Waiting for data'), findsOneWidget);
  });

  testWidgets('settings shows the future feeder as disabled', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: SettingsPage(uid: 'tankUid123', keyStore: _MemoryKeyStore()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Qwen3 0.6B'), findsOneWidget);
    expect(find.text('Connect to Fish Feeder'), findsOneWidget);
    expect(find.text('Soon to be added'), findsOneWidget);
    expect(find.text('tankUid123'), findsOneWidget);
  });

  testWidgets('camera page guides setup when no URL is saved',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: const TankCameraPage(uid: 'tankUid123'),
      ),
    );
    await tester.pump();

    expect(find.text('No camera yet'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
  });

  testWidgets('camera page shows a snapshot and AI indicators',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    SharedPreferences.setMockInitialValues(<String, Object>{
      'camera_snapshot_url': 'http://camera.local/capture',
    });
    final image = img.Image(width: 24, height: 18);
    for (var y = 0; y < 18; y++) {
      for (var x = 0; x < 24; x++) {
        image.setPixelRgb(x, y, 20, 120, 90);
      }
    }
    final bytes = Uint8List.fromList(img.encodePng(image));
    final features = CameraFeatures(
      width: 24,
      height: 18,
      meanBrightness: 100,
      contrast: 30,
      sharpness: 12,
      redMean: 20,
      greenMean: 120,
      blueMean: 90,
      capturedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: TankCameraPage(
          uid: 'tankUid123',
          cameraService: _FakeCameraService(
            bytes: bytes,
            features: features,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('What the AI sees'), findsOneWidget);
    expect(find.text('INDICATORS'), findsOneWidget);

    // Dispose the page so its 4-second refresh timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('AI orb is tappable and labelled', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: Center(child: AiOrb(onTap: () => tapped = true)),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('AI tank summary'), findsOneWidget);
    await tester.tap(find.byType(AiOrb));
    expect(tapped, isTrue);
  });

  testWidgets('settings switches between the Qwen and Gemini cards',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: SettingsPage(uid: 'tankUid123', keyStore: _MemoryKeyStore()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Qwen3 0.6B'), findsOneWidget);

    await tester.tap(find.text('Gemini'));
    await tester.pump();

    expect(find.text('Gemini cloud'), findsOneWidget);
    expect(find.text('Qwen3 0.6B'), findsNothing);
  });

  testWidgets('AI sheet points to Settings when Gemini has no key',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_provider': 'gemini',
    });
    final service = AiSummaryService(
      gemini: GeminiService(keyStore: _MemoryKeyStore()),
      qwenStatus: () async => QwenStatus.missing,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: AiSummarySheet(uid: 'tankUid123', service: service),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('no API key is saved'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
