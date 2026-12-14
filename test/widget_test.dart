import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thesis_app_fish/ai_summary_sheet.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/models/fish_analysis.dart';
import 'package:thesis_app_fish/services/ai_summary_service.dart';
import 'package:thesis_app_fish/services/api_key_store.dart';
import 'package:thesis_app_fish/services/app_preferences.dart';
import 'package:thesis_app_fish/services/fish_analysis_service.dart';
import 'package:thesis_app_fish/services/gallery_picker.dart';
import 'package:thesis_app_fish/services/gemini_service.dart';
import 'package:thesis_app_fish/services/live_camera_service.dart';
import 'package:thesis_app_fish/services/photo_library.dart';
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

class _FakeLiveCamera implements LiveCamera {
  bool _ready = false;
  int captures = 0;
  bool disposed = false;

  @override
  Future<void> initialize() async => _ready = true;

  @override
  bool get isReady => _ready;

  @override
  double get previewAspectRatio => 4 / 3;

  @override
  Widget buildPreview() => const ColoredBox(color: Colors.black);

  @override
  Future<CameraFrame> capture() async {
    captures++;
    return CameraFrame(bytes: Uint8List.fromList([1, 2, 3, 4]));
  }

  @override
  Future<void> pausePreview() async {}

  @override
  Future<void> resumePreview() async {}

  @override
  Future<void> dispose() async => disposed = true;
}

class _FakeFishAnalyzer implements FishAnalyzer {
  _FakeFishAnalyzer({this.hasGeminiKey = true, this.result, this.error});

  bool hasGeminiKey;
  FishAnalysis? result;
  Object? error;
  int calls = 0;
  Uint8List? lastFrame;
  String? lastMimeType;

  @override
  Future<bool> hasKey() async => hasGeminiKey;

  @override
  Future<FishAnalysis> analyze(
    Uint8List frame, {
    required String model,
    String mimeType = 'image/jpeg',
    DateTime? now,
  }) async {
    calls++;
    lastFrame = frame;
    lastMimeType = mimeType;
    final failure = error;
    if (failure != null) throw failure;
    return result ??
        FishAnalysis(
          text: 'Two fish visible.',
          analyzedAt: now ?? DateTime.now(),
          model: model,
        );
  }

  @override
  void dispose() {}
}

class _FakeGalleryPicker implements GalleryPicker {
  GalleryPhoto? photo;
  Object? error;
  int picks = 0;

  @override
  Future<GalleryPhoto?> pickPhoto() async {
    picks++;
    final failure = error;
    if (failure != null) throw failure;
    return photo;
  }
}

class _FakePhotoLibrary implements PhotoLibrary {
  int saves = 0;
  CameraFrame? saved;
  Object? error;

  @override
  Future<void> save(CameraFrame frame) async {
    saves++;
    saved = frame;
    final failure = error;
    if (failure != null) throw failure;
  }
}

Future<void> _pumpCamera(
  WidgetTester tester,
  _FakeLiveCamera camera,
  _FakeFishAnalyzer analyzer, {
  _FakePhotoLibrary? photos,
  _FakeGalleryPicker? gallery,
  Size size = const Size(800, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.theme,
      home: TankCameraPage(
        camera: camera,
        analyzer: analyzer,
        photoLibrary: photos ?? _FakePhotoLibrary(),
        galleryPicker: gallery ?? _FakeGalleryPicker(),
        modelLoader: () async => 'gemini-test',
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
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

  testWidgets('camera page starts a live preview', (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer();
    await _pumpCamera(tester, camera, analyzer);

    expect(camera.isReady, isTrue);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Analyze fish'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    final preview = find.byKey(const Key('live-camera-preview'));
    expect(preview, findsOneWidget);
    expect(tester.getSize(preview), const Size(800, 1600));
    final frame = find.byKey(const Key('live-camera-frame'));
    final frameSize = tester.getSize(frame);
    expect(frameSize.width / frameSize.height, closeTo(3 / 4, 0.001));
    expect(
      find.text('Point at a fish, or analyze one from your gallery.'),
      findsOneWidget,
    );
  });

  testWidgets('camera preview stays undistorted in landscape', (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer();
    await _pumpCamera(
      tester,
      camera,
      analyzer,
      size: const Size(1600, 800),
    );

    final preview = find.byKey(const Key('live-camera-preview'));
    expect(tester.getSize(preview), const Size(1600, 800));
    final frame = find.byKey(const Key('live-camera-frame'));
    final frameSize = tester.getSize(frame);
    expect(frameSize.width / frameSize.height, closeTo(4 / 3, 0.001));
  });

  testWidgets('take photo saves to the gallery without analyzing',
      (tester) async {
    final camera = _FakeLiveCamera();
    final photos = _FakePhotoLibrary();
    final analyzer = _FakeFishAnalyzer();
    await _pumpCamera(tester, camera, analyzer, photos: photos);

    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(camera.captures, 1);
    expect(photos.saves, 1);
    expect(photos.saved, isNotNull);
    expect(analyzer.calls, 0);
    expect(find.text('Photo saved to your gallery.'), findsOneWidget);
  });

  testWidgets('take photo reports a gallery save failure', (tester) async {
    final camera = _FakeLiveCamera();
    final photos = _FakePhotoLibrary()
      ..error = const PhotoSaveException('Photo access was denied.');
    final analyzer = _FakeFishAnalyzer();
    await _pumpCamera(tester, camera, analyzer, photos: photos);

    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(camera.captures, 1);
    expect(photos.saves, 1);
    expect(analyzer.calls, 0);
    expect(find.text('Photo access was denied.'), findsOneWidget);
  });

  testWidgets('analyze fish shows and saves the Gemini result', (tester) async {
    final camera = _FakeLiveCamera();
    final analyzedAt = DateTime(2026, 12, 14, 10, 0);
    final analyzer = _FakeFishAnalyzer(
      result: FishAnalysis(
        text: 'Two rummy-nose tetras are visible; the water looks clear.',
        analyzedAt: analyzedAt,
        model: 'gemini-test',
      ),
    );
    await _pumpCamera(tester, camera, analyzer);

    await tester.tap(find.text('Analyze fish'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(camera.captures, 1);
    expect(analyzer.calls, 1);
    expect(
      find.textContaining('Two rummy-nose tetras'),
      findsOneWidget,
    );
    expect(find.text('GEMINI'), findsOneWidget);

    final saved = await AppPreferences.lastFishAnalysis();
    expect(saved, isNotNull);
    expect(saved!.text, contains('Two rummy-nose tetras'));
    expect(saved.model, 'gemini-test');
  });

  testWidgets('gallery photo is analyzed without using the camera',
      (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer();
    final gallery = _FakeGalleryPicker()
      ..photo = GalleryPhoto(
        bytes: Uint8List.fromList([9, 8, 7]),
        mimeType: 'image/png',
      );
    await _pumpCamera(tester, camera, analyzer, gallery: gallery);

    await tester.tap(find.text('Gallery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(gallery.picks, 1);
    expect(camera.captures, 0);
    expect(analyzer.calls, 1);
    expect(analyzer.lastMimeType, 'image/png');
    expect(analyzer.lastFrame, orderedEquals([9, 8, 7]));
    expect(find.textContaining('Two fish visible'), findsOneWidget);

    final saved = await AppPreferences.lastFishAnalysis();
    expect(saved, isNotNull);
    expect(saved!.text, 'Two fish visible.');
  });

  testWidgets('canceling the gallery picker leaves the camera ready',
      (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer();
    final gallery = _FakeGalleryPicker();
    await _pumpCamera(tester, camera, analyzer, gallery: gallery);

    await tester.tap(find.text('Gallery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(gallery.picks, 1);
    expect(analyzer.calls, 0);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('Analyze fish'), findsOneWidget);
  });

  testWidgets('gallery pick failure is explained', (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer();
    final gallery = _FakeGalleryPicker()
      ..error = const GalleryPhotoException(
        'That photo is empty. Choose another image.',
      );
    await _pumpCamera(tester, camera, analyzer, gallery: gallery);

    await tester.tap(find.text('Gallery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(camera.captures, 0);
    expect(analyzer.calls, 0);
    expect(
      find.text('That photo is empty. Choose another image.'),
      findsOneWidget,
    );
  });

  testWidgets('camera page points to Settings without a Gemini key',
      (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer(hasGeminiKey: false);
    await _pumpCamera(tester, camera, analyzer);

    expect(find.text('Add Gemini key to analyze'), findsOneWidget);
    expect(
      find.textContaining('Fish analysis needs a Gemini key'),
      findsOneWidget,
    );
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('camera page reports an analysis failure', (tester) async {
    final camera = _FakeLiveCamera();
    final analyzer = _FakeFishAnalyzer(
      error: const GeminiException(
        GeminiErrorKind.network,
        'No internet connection.',
      ),
    );
    await _pumpCamera(tester, camera, analyzer);

    await tester.tap(find.text('Analyze fish'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(camera.captures, 1);
    expect(find.text('No internet connection.'), findsOneWidget);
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
