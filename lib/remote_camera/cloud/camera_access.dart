import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

const int minCameraKeyLength = 16;

class CameraRelay {
  const CameraRelay({
    this.url = '',
    this.username = '',
    this.credential = '',
  });

  final String url;
  final String username;
  final String credential;

  bool get isConfigured => url.trim().isNotEmpty;

  List<Map<String, String>> get iceServers => [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
        if (isConfigured)
          {
            'urls': url.trim(),
            if (username.trim().isNotEmpty) 'username': username.trim(),
            if (credential.trim().isNotEmpty) 'credential': credential.trim(),
          },
      ];

  Map<String, Object> toJson() => {
        'url': url.trim(),
        'username': username.trim(),
        'credential': credential.trim(),
      };

  factory CameraRelay.fromJson(Map<dynamic, dynamic> json) {
    String text(String key) => (json[key] as String?)?.trim() ?? '';
    final url = text('url');
    if (url.isNotEmpty &&
        !url.startsWith('turn:') &&
        !url.startsWith('turns:')) {
      throw const FormatException('The relay URL must start with turn:.');
    }
    return CameraRelay(
      url: url,
      username: text('username'),
      credential: text('credential'),
    );
  }
}

class CameraAccess {
  CameraAccess({
    required String tankId,
    required String cameraKey,
    this.relay = const CameraRelay(),
  })  : tankId = tankId.trim(),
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
  final CameraRelay relay;

  String get roomId => cameraRoomId(tankId: tankId, cameraKey: cameraKey);

  String get fingerprint => roomId.substring(0, 6).toUpperCase();

  String get setupCode => encodeCameraSetup(tankId, cameraKey, relay: relay);

  static CameraAccess generate({
    required String tankId,
    Random? random,
    CameraRelay relay = const CameraRelay(),
  }) {
    return CameraAccess(
      tankId: tankId,
      cameraKey: createCameraKey(random: random),
      relay: relay,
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
    final relayData = decoded['relay'];
    final relay = relayData is Map
        ? CameraRelay.fromJson(relayData)
        : const CameraRelay();
    return CameraAccess(tankId: tankId, cameraKey: cameraKey, relay: relay);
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

String encodeCameraSetup(
  String tankId,
  String cameraKey, {
  CameraRelay relay = const CameraRelay(),
}) {
  final access = CameraAccess(
    tankId: tankId,
    cameraKey: cameraKey,
    relay: relay,
  );
  final json = jsonEncode({
    'v': 1,
    'tankId': access.tankId,
    'cameraKey': access.cameraKey,
    if (relay.isConfigured) 'relay': relay.toJson(),
  });
  return base64UrlEncode(utf8.encode(json)).replaceAll('=', '');
}
