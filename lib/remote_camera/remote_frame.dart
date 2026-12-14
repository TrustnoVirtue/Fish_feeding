import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'captured_frame.dart';

Future<CapturedFrame> captureRemoteFrame(MediaStream? stream) async {
  if (stream == null) {
    throw const CapturedFrameException('The camera video is not ready yet.');
  }
  final tracks = stream.getVideoTracks();
  if (tracks.isEmpty) {
    throw const CapturedFrameException('The camera has no video track.');
  }
  final buffer = await tracks.first.captureFrame();
  return capturedFrameFromBytes(buffer.asUint8List());
}
