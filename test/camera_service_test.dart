import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:thesis_app_fish/services/camera_service.dart';

img.Image _solid(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  return image;
}

Uint8List _png(img.Image image) =>
    Uint8List.fromList(img.encodePng(image));

Uint8List _jpeg(img.Image image) =>
    Uint8List.fromList(img.encodeJpg(image, quality: 90));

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

      final sharp = CameraAnalyzer.analyze(_png(checker), capturedAt: capturedAt);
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

  group('CameraService', () {
    test('fetches a JPEG and adds a cache-busting timestamp', () async {
      final jpeg = _jpeg(_solid(40, 30, 80, 160, 200));
      Uri? requested;
      final service = CameraService(
        client: MockClient((request) async {
          requested = request.url;
          return http.Response.bytes(
            jpeg,
            200,
            headers: const {'content-type': 'image/jpeg'},
          );
        }),
      );

      final snapshot =
          await service.fetch('http://192.168.1.50/capture');
      service.dispose();

      expect(snapshot.features.width, 40);
      expect(snapshot.features.height, 30);
      expect(requested, isNotNull);
      expect(requested!.host, '192.168.1.50');
      expect(requested!.path, '/capture');
      expect(requested!.queryParameters.containsKey('_ts'), isTrue);
    });

    test('rejects malformed URLs before making a request', () async {
      final service = CameraService(
        client: MockClient((_) async => http.Response('', 200)),
      );

      await expectLater(
        service.fetch('192.168.1.50/capture'),
        throwsA(isA<CameraException>()),
      );
      service.dispose();
    });

    test('reports HTTP errors', () async {
      final service = CameraService(
        client: MockClient((_) async => http.Response('nope', 503)),
      );

      await expectLater(
        service.fetch('http://camera/capture'),
        throwsA(
          isA<CameraException>().having(
            (error) => error.message,
            'message',
            contains('503'),
          ),
        ),
      );
      service.dispose();
    });

    test('rejects non-image responses', () async {
      final service = CameraService(
        client: MockClient((_) async => http.Response('hello', 200)),
      );

      await expectLater(
        service.fetch('http://camera/capture'),
        throwsA(isA<CameraException>()),
      );
      service.dispose();
    });
  });
}
