import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/camera_source_sheet.dart';
import 'package:thesis_app_fish/remote_camera/captured_frame.dart';
import 'package:thesis_app_fish/remote_camera/cloud/camera_access.dart';
import 'package:thesis_app_fish/remote_camera/cloud/cloud_camera_room.dart';
import 'package:thesis_app_fish/remote_camera/pairing_payload.dart';
import 'package:thesis_app_fish/remote_camera/signal_message.dart';

void main() {
  test('pairing payload round-trips through QR text', () {
    const url =
        'ws://192.168.1.20:8123/camera?token=0123456789abcdef0123456789abcdef';
    final payload = PairingPayload(Uri.parse(url));

    final decoded = PairingPayload.decode(payload.encode());

    expect(decoded.endpoint, payload.endpoint);
    expect(decoded.address, '192.168.1.20:8123');
  });

  test('pairing payload rejects malformed codes', () {
    expect(
      () => PairingPayload.decode('not json'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => PairingPayload.decode(
        '{"v":1,"url":"http://a:1/camera?token=1234567890123456"}',
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => PairingPayload.decode(
        '{"v":1,"url":"ws://a:1/camera?token=short"}',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('signal messages round-trip', () {
    final offer =
        SignalMessage.decode(SignalMessage.offer('v=0 offer').encode());
    expect(offer.type, SignalType.offer);
    expect(offer.sdp, 'v=0 offer');

    final bye = SignalMessage.decode(SignalMessage.bye().encode());
    expect(bye.type, SignalType.bye);
    expect(bye.sdp, isNull);
    expect(SignalMessage.tryDecode('{"v":1,"type":"offer"}'), isNull);
  });

  test('detects supported captured frame formats', () {
    expect(
      capturedFrameFromBytes(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]))
          .mimeType,
      'image/jpeg',
    );
    expect(
      capturedFrameFromBytes(
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      ).mimeType,
      'image/png',
    );
    expect(
      () => capturedFrameFromBytes(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<CapturedFrameException>()),
    );
  });

  test('cloud camera setup code round-trips', () {
    const tankId = 'tank-123';
    const key = '0123456789abcdef0123456789abcdef';
    const relay = CameraRelay(
      url: 'turns:relay.example:5349',
      username: 'relay-user',
      credential: 'relay-pass',
    );
    final decoded = CameraAccess.decodeSetupCode(
      encodeCameraSetup(tankId, key, relay: relay),
    );

    expect(decoded.tankId, tankId);
    expect(decoded.cameraKey, key);
    expect(decoded.relay.url, relay.url);
    expect(decoded.relay.username, relay.username);
    expect(decoded.relay.credential, relay.credential);
  });

  test('cloud camera room id matches the host derivation', () {
    expect(
      cameraRoomId(
        tankId: 'tank-123',
        cameraKey: '0123456789abcdef0123456789abcdef',
      ),
      'eMuJ9XdBaviNXLZPQ5y4Ghvakat-1XEDeMLL4gFr2AY',
    );
  });

  test('cloud camera session freshness expires', () {
    final now = DateTime(2026, 12, 14, 10);
    final heartbeat =
        now.subtract(const Duration(seconds: 5)).millisecondsSinceEpoch;
    final session = CloudCameraSession(
      sessionId: 'session',
      hostId: 'host',
      hostName: 'Camera',
      startedAt: heartbeat,
      heartbeatAt: heartbeat,
    );

    expect(session.isFresh(now: now), isTrue);
    expect(
      session.isFresh(now: now.add(const Duration(seconds: 30))),
      isFalse,
    );
    final next = CloudCameraSession(
      sessionId: 'next',
      hostId: 'other-host',
      hostName: 'Other camera',
      startedAt: heartbeat,
      heartbeatAt: heartbeat,
    );
    expect(
      canClaimCameraSession(next: next, existing: session, now: now),
      isFalse,
    );
    expect(
      canClaimCameraSession(
        next: next,
        existing: session,
        override: true,
        replaceSessionId: 'session',
        now: now,
      ),
      isTrue,
    );
  });

  testWidgets('camera source sheet offers both camera choices', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => unawaited(showCameraSourceSheet(context)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Open live camera'), findsOneWidget);
    expect(find.text('This phone'), findsOneWidget);
    expect(find.text('Remote camera'), findsOneWidget);
  });
}
