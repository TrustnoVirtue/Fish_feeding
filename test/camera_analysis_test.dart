import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thesis_app_fish/services/camera_analysis.dart';

img.Image _solid(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  return image;
}

Uint8List _png(img.Image image) => Uint8List.fromList(img.encodePng(image));

void main() {
  final capturedAt = DateTime(2026, 1, 1, 12);

  group('CameraAnalyzer', () {
    test('solid white frame is bright with no contrast', () {
      final features = CameraAnalyzer.analyze(
        _png(_solid(40, 30, 255, 255, 255)),
        capturedAt: capturedAt,
      );

      expect(features, isNotNull);
      expect(features!.width, 40);
      expect(features.height, 30);
      expect(features.meanBrightness, closeTo(255, 1));
      expect(features.contrast, closeTo(0, 1));
      expect(features.sharpness, closeTo(0, 0.5));
      expect(features.brightnessLabel, 'bright');
    });

    test('solid black frame is dim', () {
      final features = CameraAnalyzer.analyze(
        _png(_solid(40, 30, 0, 0, 0)),
        capturedAt: capturedAt,
      );

      expect(features, isNotNull);
      expect(features!.meanBrightness, closeTo(0, 1));
      expect(features.brightnessLabel, 'dim');
    });

    test('green frame reports a green cast', () {
      final features = CameraAnalyzer.analyze(
        _png(_solid(20, 20, 0, 255, 0)),
        capturedAt: capturedAt,
      );

      expect(features, isNotNull);
      expect(features!.greenCast, greaterThan(100));
      expect(features.colorLabel, 'green tint');
    });

    test('half black / half white frame has high contrast', () {
      final image = img.Image(width: 40, height: 30);
      for (var y = 0; y < 30; y++) {
        for (var x = 0; x < 40; x++) {
          final value = x < 20 ? 0 : 255;
          image.setPixelRgb(x, y, value, value, value);
        }
      }
      final features = CameraAnalyzer.analyze(
        _png(image),
        capturedAt: capturedAt,
      );

      expect(features, isNotNull);
      expect(features!.contrast, greaterThan(100));
      expect(features.contrastLabel, 'high');
    });

    test('checkerboard is sharper than a flat frame', () {
      final checker = img.Image(width: 32, height: 32);
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 32; x++) {
          final value = (x ~/ 2 + y ~/ 2).isEven ? 0 : 255;
          checker.setPixelRgb(x, y, value, value, value);
        }
      }

      final sharp =
          CameraAnalyzer.analyze(_png(checker), capturedAt: capturedAt);
      final flat = CameraAnalyzer.analyze(
        _png(_solid(32, 32, 120, 120, 120)),
        capturedAt: capturedAt,
      );

      expect(sharp, isNotNull);
      expect(flat, isNotNull);
      expect(sharp!.sharpness, greaterThan(flat!.sharpness + 10));
    });

    test('invalid bytes return null', () {
      expect(
        CameraAnalyzer.analyze(Uint8List.fromList([1, 2, 3, 4])),
        isNull,
      );
    });
  });

  group('CameraFeatures persistence', () {
    test('round-trips through JSON', () {
      final features = CameraFeatures(
        width: 640,
        height: 480,
        meanBrightness: 91.5,
        contrast: 21.5,
        sharpness: 5.5,
        redMean: 101,
        greenMean: 121,
        blueMean: 96,
        capturedAt: capturedAt,
      );

      final decoded = CameraFeatures.fromJson(
        jsonDecode(jsonEncode(features.toJson())),
      );

      expect(decoded, isNotNull);
      expect(decoded!.width, 640);
      expect(decoded.height, 480);
      expect(decoded.meanBrightness, closeTo(91.5, 0.001));
      expect(decoded.greenCast, closeTo(22.5, 0.001));
      expect(decoded.capturedAt, capturedAt);
    });

    test('rejects malformed persisted data', () {
      expect(CameraFeatures.fromJson(null), isNull);
      expect(CameraFeatures.fromJson(<String, Object?>{}), isNull);
      expect(
        CameraFeatures.fromJson({
          'width': 640,
          'height': 480,
          'meanBrightness': double.nan,
          'contrast': 20,
          'sharpness': 5,
          'redMean': 100,
          'greenMean': 120,
          'blueMean': 95,
          'capturedAt': capturedAt.toIso8601String(),
        }),
        isNull,
      );
    });
  });
}
