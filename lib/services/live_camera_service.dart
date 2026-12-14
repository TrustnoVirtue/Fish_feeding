import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

class CameraFrame {
  const CameraFrame({required this.bytes, this.mimeType = 'image/jpeg'});

  final Uint8List bytes;
  final String mimeType;
}

class LiveCameraException implements Exception {
  const LiveCameraException(this.message);

  final String message;

  @override
  String toString() => message;
}

String liveCameraErrorMessage(Object error) {
  if (error is LiveCameraException) return error.message;
  if (error is CameraException) {
    final code = error.code.toLowerCase();
    if (code.contains('access') || code.contains('permission')) {
      return 'Camera access is required for the live view. Allow it in '
          'Android Settings and try again.';
    }
    if (code.contains('notfound') ||
        code.contains('notavailable') ||
        code.contains('nocamera')) {
      return 'No camera is available on this device.';
    }
  }
  return 'Could not start the live camera. Close other camera apps and try '
      'again.';
}

abstract class LiveCamera {
  Future<void> initialize();

  bool get isReady;

  double get previewAspectRatio;

  Widget buildPreview();

  Future<CameraFrame> capture();

  Future<void> pausePreview();

  Future<void> resumePreview();

  Future<void> dispose();
}

class PhoneLiveCamera implements LiveCamera {
  CameraController? _controller;
  bool _disposed = false;

  @override
  bool get isReady => _controller?.value.isInitialized ?? false;

  @override
  double get previewAspectRatio {
    final ratio = _controller?.value.aspectRatio;
    if (ratio == null || !ratio.isFinite || ratio <= 0) return 4 / 3;
    return ratio;
  }

  @override
  Future<void> initialize() async {
    if (_disposed) {
      throw const LiveCameraException('The camera page was already closed.');
    }
    final existing = _controller;
    if (existing != null && existing.value.isInitialized) return;
    if (existing != null) {
      await existing.dispose();
      _controller = null;
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const LiveCameraException('No camera is available on this device.');
    }
    final selected = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final controller = CameraController(
      selected,
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      rethrow;
    }
    if (_disposed) {
      await controller.dispose();
      throw const LiveCameraException('The camera page was already closed.');
    }
    _controller = controller;
  }

  @override
  Widget buildPreview() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return CameraPreview(controller);
  }

  @override
  Future<CameraFrame> capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw const LiveCameraException('The camera is still starting.');
    }
    final file = await controller.takePicture();
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const LiveCameraException(
        'The camera returned an empty frame. Try again.',
      );
    }
    return CameraFrame(
      bytes: bytes,
      mimeType: file.mimeType ?? 'image/jpeg',
    );
  }

  @override
  Future<void> pausePreview() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.pausePreview();
    } catch (_) {
      // The camera may already be paused by the OS.
    }
  }

  @override
  Future<void> resumePreview() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.resumePreview();
    } catch (_) {
      // The preview may already be running.
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final controller = _controller;
    _controller = null;
    if (controller != null) await controller.dispose();
  }
}
