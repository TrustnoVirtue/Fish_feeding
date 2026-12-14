import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

const int minCameraKeyLength = 16;

class CameraAccess {
  CameraAccess({required String tankId, required String cameraKey})
      : tankId = tankId.trim(),
        cameraKey = cameraKey.trim() {
    if (this.tankId.isEmpty) {
      throw const FormatException('Enter the Tank ID from AquaSmart.');
    }
    if (this.cameraKey.length < minCameraKeyLength) {
      throw const FormatException('The camera key is too short.');
    }
  }

  final String tankId;
  final String cameraKey;

  String get roomId => cameraRoomId(tankId: tankId, cameraKey: cameraKey);

  String get setupCode => encodeCameraSetup(tankId, cameraKey);

  static CameraAccess generate({required String tankId, Random? random}) {
    return CameraAccess(
      tankId: tankId,
      cameraKey: createCameraKey(random: random),
    );
  }

  static CameraAccess decodeSetupCode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(raw.trim()))),
      );
    } on FormatException {
      throw const FormatException('That setup code is not valid.');
    }
    if (decoded is! Map || decoded['v'] != 1) {
      throw const FormatException('That setup code is not supported.');
    }
    final tankId = decoded['tankId'];
    final cameraKey = decoded['cameraKey'];
    if (tankId is! String || cameraKey is! String) {
      throw const FormatException('The setup code is incomplete.');
    }
    return CameraAccess(tankId: tankId, cameraKey: cameraKey);
  }
}

String createCameraKey({Random? random}) {
  final source = random ?? Random.secure();
  final bytes = List<int>.generate(24, (_) => source.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

String cameraRoomId({required String tankId, required String cameraKey}) {
  final access = CameraAccess(tankId: tankId, cameraKey: cameraKey);
  final digest = sha256.convert(
    utf8.encode('aquacam:v1:${access.tankId}:${access.cameraKey}'),
  );
  return base64UrlEncode(digest.bytes).replaceAll('=', '');
}

String encodeCameraSetup(String tankId, String cameraKey) {
  final access = CameraAccess(tankId: tankId, cameraKey: cameraKey);
  final json = jsonEncode({
    'v': 1,
    'tankId': access.tankId,
    'cameraKey': access.cameraKey,
  });
  return base64UrlEncode(utf8.encode(json)).replaceAll('=', '');
}
