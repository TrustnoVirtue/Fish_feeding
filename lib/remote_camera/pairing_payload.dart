import 'dart:convert';

class PairingPayload {
  const PairingPayload(this.endpoint);

  static const int version = 1;

  final Uri endpoint;

  String get token => endpoint.queryParameters['token'] ?? '';

  String get address => '${endpoint.host}:${endpoint.port}';

  String encode() => jsonEncode({'v': version, 'url': endpoint.toString()});

  static PairingPayload decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('This is not an AquaCam pairing code.');
    }
    if (decoded is! Map || decoded['v'] != version) {
      throw const FormatException('This pairing code is not supported.');
    }
    final url = decoded['url'];
    if (url is! String) {
      throw const FormatException('This pairing code is missing an address.');
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'ws' ||
        uri.host.isEmpty ||
        !uri.hasPort ||
        uri.path != '/camera') {
      throw const FormatException('This pairing code has an invalid address.');
    }
    final token = uri.queryParameters['token'] ?? '';
    if (token.length < 16) {
      throw const FormatException('This pairing code has an invalid key.');
    }
    return PairingPayload(uri);
  }
}
