import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

/// Visual indicators extracted from one ESP32 camera frame.
///
/// This is deliberately not object recognition: the on-device Qwen model is
/// text-only, so the app decodes the JPEG and describes measurable properties
/// (brightness, contrast, sharpness, color balance) that the model can reason
/// about together with the sensor readings.
class CameraFeatures {
  const CameraFeatures({
    required this.width,
    required this.height,
    required this.meanBrightness,
    required this.contrast,
    required this.sharpness,
    required this.redMean,
    required this.greenMean,
    required this.blueMean,
    required this.capturedAt,
  });

  final int width;
  final int height;
  final double meanBrightness;
  final double contrast;
  final double sharpness;
  final double redMean;
  final double greenMean;
  final double blueMean;
  final DateTime capturedAt;

  double get greenCast => greenMean - (redMean + blueMean) / 2;

  String get brightnessLabel => meanBrightness < 60
      ? 'dim'
      : meanBrightness > 190
          ? 'bright'
          : 'normal';

  String get contrastLabel =>
      contrast < 25 ? 'low' : (contrast > 70 ? 'high' : 'moderate');

  String get sharpnessLabel =>
      sharpness < 8 ? 'soft' : (sharpness > 30 ? 'sharp' : 'moderate');

  String get colorLabel {
    if (greenCast > 10) return 'green tint';
    if (greenCast < -10) return 'magenta tint';
    return 'neutral';
  }

  /// Compact factual line for the AI prompt.
  String describe() {
    return 'Camera frame ${width}x$height captured at ${_time(capturedAt)}; '
        'brightness ${meanBrightness.toStringAsFixed(0)}/255 ($brightnessLabel); '
        'contrast ${contrast.toStringAsFixed(0)} ($contrastLabel); '
        'sharpness ${sharpness.toStringAsFixed(1)} ($sharpnessLabel); '
        'RGB means ${redMean.toStringAsFixed(0)}/'
        '${greenMean.toStringAsFixed(0)}/${blueMean.toStringAsFixed(0)} '
        '($colorLabel ${greenCast >= 0 ? '+' : ''}'
        '${greenCast.toStringAsFixed(1)}).';
  }

  static String _time(DateTime value) {
    final m = value.month.toString().padLeft(2, '0');
    final d = value.day.toString().padLeft(2, '0');
    final h = value.hour.toString().padLeft(2, '0');
    final min = value.minute.toString().padLeft(2, '0');
    return '$m-$d $h:$min';
  }
}

class CameraSnapshot {
  const CameraSnapshot({required this.bytes, required this.features});

  final Uint8List bytes;
  final CameraFeatures features;
}

class CameraException implements Exception {
  const CameraException(this.message);

  final String message;

  @override
  String toString() => message;
}

String cameraErrorMessage(Object error) {
  if (error is TimeoutException) {
    return 'Camera timed out. Check that the ESP32 is powered and on the '
        'same Wi-Fi.';
  }
  if (error is CameraException) return error.message;
  return 'Could not reach the camera. Check the URL and network.';
}

/// Fetches JPEG snapshots from an ESP32 camera endpoint and extracts visual
/// indicators. Works with the `/capture` endpoint of the ESP32 CameraWebServer
/// example (or any endpoint returning a single JPEG).
class CameraService {
  CameraService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<CameraSnapshot> fetch(
    String url, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final trimmed = url.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !parsed.hasScheme ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      throw const CameraException(
        'Enter a full camera URL, for example http://192.168.1.50/capture',
      );
    }

    final uri = parsed.replace(
      queryParameters: {
        ...parsed.queryParameters,
        '_ts': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    );

    final response = await _client.get(
      uri,
      headers: const {'Cache-Control': 'no-cache'},
    ).timeout(timeout);

    if (response.statusCode != 200) {
      throw CameraException(
        'Camera returned HTTP ${response.statusCode}.',
      );
    }
    final bytes = response.bodyBytes;
    if (bytes.isEmpty) {
      throw const CameraException('Camera returned an empty image.');
    }
    final features = CameraAnalyzer.analyze(bytes);
    if (features == null) {
      throw const CameraException(
        'Camera response is not a decodable JPEG/PNG image.',
      );
    }
    return CameraSnapshot(bytes: bytes, features: features);
  }

  void dispose() => _client.close();
}

/// Pure image math, unit-testable without a camera or network.
class CameraAnalyzer {
  const CameraAnalyzer._();

  static CameraFeatures? analyze(
    Uint8List bytes, {
    DateTime? capturedAt,
    int maxSampleSide = 128,
  }) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width == 0 || decoded.height == 0) {
      return null;
    }

    final longest = math.max(decoded.width, decoded.height);
    final img.Image sample;
    if (longest > maxSampleSide) {
      final scale = maxSampleSide / longest;
      sample = img.copyResize(
        decoded,
        width: math.max(1, (decoded.width * scale).round()),
        height: math.max(1, (decoded.height * scale).round()),
        interpolation: img.Interpolation.average,
      );
    } else {
      sample = decoded;
    }

    final w = sample.width;
    final h = sample.height;
    final count = w * h;
    final gray = Float64List(count);
    double sumR = 0;
    double sumG = 0;
    double sumB = 0;
    double sumL = 0;
    double sumL2 = 0;

    var i = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final pixel = sample.getPixel(x, y);
        final r = pixel.r.toDouble();
        final g = pixel.g.toDouble();
        final b = pixel.b.toDouble();
        final luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        gray[i++] = luminance;
        sumR += r;
        sumG += g;
        sumB += b;
        sumL += luminance;
        sumL2 += luminance * luminance;
      }
    }
    if (count == 0) return null;

    final meanL = sumL / count;
    final variance = math.max(0.0, sumL2 / count - meanL * meanL);
    final contrast = math.sqrt(variance);

    double lapSum = 0;
    double lapSum2 = 0;
    var lapCount = 0;
    if (w >= 3 && h >= 3) {
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final index = y * w + x;
          final lap = 4 * gray[index] -
              gray[index - 1] -
              gray[index + 1] -
              gray[index - w] -
              gray[index + w];
          lapSum += lap;
          lapSum2 += lap * lap;
          lapCount++;
        }
      }
    }
    final sharpness = lapCount == 0
        ? 0.0
        : math.sqrt(
            math.max(0.0, lapSum2 / lapCount - (lapSum / lapCount) * (lapSum / lapCount)),
          );

    return CameraFeatures(
      width: decoded.width,
      height: decoded.height,
      meanBrightness: meanL,
      contrast: contrast,
      sharpness: sharpness,
      redMean: sumR / count,
      greenMean: sumG / count,
      blueMean: sumB / count,
      capturedAt: capturedAt ?? DateTime.now(),
    );
  }
}
