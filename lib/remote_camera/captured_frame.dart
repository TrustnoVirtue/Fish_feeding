import 'dart:typed_data';

class CapturedFrame {
  const CapturedFrame({required this.bytes, required this.mimeType});

  final Uint8List bytes;
  final String mimeType;
}

class CapturedFrameException implements Exception {
  const CapturedFrameException(this.message);

  final String message;

  @override
  String toString() => message;
}

CapturedFrame capturedFrameFromBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const CapturedFrameException('The camera returned an empty photo.');
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return CapturedFrame(bytes: bytes, mimeType: 'image/jpeg');
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return CapturedFrame(bytes: bytes, mimeType: 'image/png');
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return CapturedFrame(bytes: bytes, mimeType: 'image/webp');
  }
  throw const CapturedFrameException(
    'That camera frame is not a supported image. Try again.',
  );
}
