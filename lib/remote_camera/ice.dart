import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

const Map<String, dynamic> peerConfiguration = {
  'iceServers': <Map<String, dynamic>>[
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
  ],
  'sdpSemantics': 'unified-plan',
  'bundlePolicy': 'max-bundle',
  'rtcpMuxPolicy': 'require',
};

Future<RTCSessionDescription> waitForIce(
  RTCPeerConnection peer, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final state = await peer.getIceGatheringState();
  if (state != RTCIceGatheringState.RTCIceGatheringStateComplete) {
    final completer = Completer<void>();
    peer.onIceGatheringState = (next) {
      if (next == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !completer.isCompleted) {
        completer.complete();
      }
    };
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      // Send the candidates gathered so far rather than hanging forever.
    }
  }
  final description = await peer.getLocalDescription();
  if (description == null || (description.sdp ?? '').isEmpty) {
    throw StateError('The camera could not prepare a connection.');
  }
  return description;
}
