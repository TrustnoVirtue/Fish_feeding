import 'dart:convert';

enum SignalType { offer, answer, bye }

class SignalMessage {
  const SignalMessage._(this.type, this.sdp);

  static const int version = 1;

  final SignalType type;
  final String? sdp;

  factory SignalMessage.offer(String sdp) =>
      SignalMessage._(SignalType.offer, sdp);

  factory SignalMessage.answer(String sdp) =>
      SignalMessage._(SignalType.answer, sdp);

  factory SignalMessage.bye() => const SignalMessage._(SignalType.bye, null);

  String encode() => jsonEncode({
        'v': version,
        'type': type.name,
        if (sdp != null) 'sdp': sdp,
      });

  static SignalMessage? tryDecode(String raw) {
    try {
      return decode(raw);
    } on FormatException {
      return null;
    }
  }

  static SignalMessage decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Invalid signaling message.');
    }
    if (decoded is! Map || decoded['v'] != version) {
      throw const FormatException('Unsupported signaling message.');
    }
    final typeName = decoded['type'];
    SignalType? type;
    for (final value in SignalType.values) {
      if (value.name == typeName) {
        type = value;
        break;
      }
    }
    if (type == null) {
      throw const FormatException('Unknown signaling message type.');
    }
    final sdp = decoded['sdp'];
    if (type != SignalType.bye && (sdp is! String || sdp.trim().isEmpty)) {
      throw const FormatException('Signaling message is missing SDP.');
    }
    return SignalMessage._(type, sdp is String ? sdp : null);
  }
}
