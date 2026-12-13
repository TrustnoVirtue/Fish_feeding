import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'camera_analysis.dart';

class PhoneCameraSnapshot {
  const PhoneCameraSnapshot({required this.bytes, required this.features});

  final Uint8List bytes;
  final CameraFeatures features;
}

class PhoneCameraException implements Exception {
  const PhoneCameraException(this.message);

  final String message;

  @override
  String toString() => message;
}

String phoneCameraErrorMessage(Object error) {
  if (error is PhoneCameraException) return error.message;
  if (error is PlatformException) {
    switch (error.code) {
      case 'camera_access_denied':
        return 'Camera access was denied. Allow it in Android Settings and try again.';
      case 'no_available_camera':
        return 'No camera is available on this device.';
      case 'camera_error':
        return 'The camera could not take a photo. Try again.';
    }
  }
  return 'Could not open the phone camera. Try again.';
}

class PhoneCameraService {
  PhoneCameraService({ImagePicker? picker}) : _picker = picker;

  ImagePicker? _picker;

  Future<PhoneCameraSnapshot?> capture() async {
    final file = await (_picker ??= ImagePicker()).pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
      requestFullMetadata: false,
    );
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    final features = CameraAnalyzer.analyze(bytes);
    if (features == null) {
      throw const PhoneCameraException(
        'Could not read that photo. Try taking another one.',
      );
    }
    return PhoneCameraSnapshot(bytes: bytes, features: features);
  }
}
