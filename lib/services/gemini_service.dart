import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'ai_prompt.dart';
import 'api_key_store.dart';

enum GeminiErrorKind {
  missingKey,
  auth,
  notFound,
  rateLimit,
  badRequest,
  blocked,
  network,
  timeout,
  server,
  empty,
}

class GeminiException implements Exception {
  const GeminiException(this.kind, this.message);

  final GeminiErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

/// Minimal REST client for the Gemini API. The API key travels only in the
/// `x-goog-api-key` header and is never written to logs or error messages.
class GeminiService {
  GeminiService({
    http.Client? client,
    ApiKeyStore? keyStore,
    this.timeout = const Duration(seconds: 30),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _keyStore = keyStore ?? SecureApiKeyStore();

  static const String _host = 'generativelanguage.googleapis.com';

  final http.Client _client;
  final bool _ownsClient;
  final ApiKeyStore _keyStore;
  final Duration timeout;

  Future<bool> hasKey() async => (await _keyStore.readGeminiKey()) != null;

  Future<String> generate(
    String prompt, {
    required String model,
    int maxOutputTokens = 700,
  }) =>
      _generate(prompt, model: model, maxOutputTokens: maxOutputTokens);

  Future<String> generateWithImage(
    Uint8List imageBytes, {
    required String mimeType,
    required String prompt,
    required String model,
    String? systemInstruction,
    int maxOutputTokens = 600,
  }) {
    if (imageBytes.isEmpty) {
      throw const GeminiException(
        GeminiErrorKind.badRequest,
        'The camera frame was empty.',
      );
    }
    return _generate(
      prompt,
      model: model,
      maxOutputTokens: maxOutputTokens,
      imageBytes: imageBytes,
      mimeType: mimeType,
      systemInstruction: systemInstruction,
    );
  }

  Future<String> _generate(
    String prompt, {
    required String model,
    required int maxOutputTokens,
    Uint8List? imageBytes,
    String? mimeType,
    String? systemInstruction,
  }) async {
    final key = await _key();
    final uri = Uri.https(
      _host,
      '/v1beta/models/${_normalizeModel(model)}:generateContent',
    );
    try {
      final response = await _client
          .post(
            uri,
            headers: _headers(key),
            body: jsonEncode(
              _body(
                prompt,
                maxOutputTokens,
                imageBytes: imageBytes,
                mimeType: mimeType,
                systemInstruction: systemInstruction,
              ),
            ),
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        throw _httpError(response.statusCode, response.body);
      }
      final text = _textFromPayload(response.body);
      if (text.trim().isEmpty) {
        throw const GeminiException(
          GeminiErrorKind.empty,
          'Gemini returned an empty response.',
        );
      }
      return text.trim();
    } on TimeoutException {
      throw const GeminiException(
        GeminiErrorKind.timeout,
        'Gemini timed out.',
      );
    } on SocketException {
      throw const GeminiException(
        GeminiErrorKind.network,
        'No internet connection.',
      );
    } on http.ClientException {
      throw const GeminiException(
        GeminiErrorKind.network,
        'Could not reach Gemini.',
      );
    }
  }

  Future<String> generateStream(
    String prompt, {
    required String model,
    required void Function(String) onToken,
    int maxOutputTokens = 700,
  }) async {
    final key = await _key();
    final uri = Uri.https(
      _host,
      '/v1beta/models/${_normalizeModel(model)}:streamGenerateContent',
      const {'alt': 'sse'},
    );
    final request = http.Request('POST', uri)
      ..headers.addAll(_headers(key))
      ..body = jsonEncode(_body(prompt, maxOutputTokens));
    final buffer = StringBuffer();
    try {
      final response = await _client.send(request).timeout(timeout);
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        throw _httpError(response.statusCode, body);
      }
      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(timeout);
      await for (final line in lines) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('data:')) continue;
        final data = trimmed.substring(5).trim();
        if (data.isEmpty || data == '[DONE]') continue;
        String text;
        try {
          text = _textFromPayload(data);
        } on FormatException {
          continue;
        }
        if (text.isEmpty) continue;
        buffer.write(text);
        onToken(text);
      }
    } on TimeoutException {
      throw const GeminiException(
        GeminiErrorKind.timeout,
        'Gemini timed out.',
      );
    } on SocketException {
      throw const GeminiException(
        GeminiErrorKind.network,
        'No internet connection.',
      );
    } on http.ClientException {
      throw const GeminiException(
        GeminiErrorKind.network,
        'Could not reach Gemini.',
      );
    }
    if (buffer.toString().trim().isEmpty) {
      throw const GeminiException(
        GeminiErrorKind.empty,
        'Gemini returned an empty response.',
      );
    }
    return buffer.toString().trim();
  }

  Future<String> testConnection({required String model}) => generate(
        'Reply with the single word: OK',
        model: model,
        maxOutputTokens: 16,
      );

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<String> _key() async {
    final key = await _keyStore.readGeminiKey();
    if (key == null) {
      throw const GeminiException(
        GeminiErrorKind.missingKey,
        'Add a Gemini API key in Settings.',
      );
    }
    return key;
  }

  Map<String, String> _headers(String key) => {
        'x-goog-api-key': key,
        'content-type': 'application/json',
      };

  Map<String, Object> _body(
    String prompt,
    int maxOutputTokens, {
    Uint8List? imageBytes,
    String? mimeType,
    String? systemInstruction,
  }) =>
      {
        'systemInstruction': {
          'parts': [
            {'text': systemInstruction ?? AiPrompt.systemInstruction},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              if (imageBytes != null)
                {
                  'inline_data': {
                    'mime_type': mimeType ?? 'image/jpeg',
                    'data': base64Encode(imageBytes),
                  },
                },
              {'text': prompt},
            ],
          },
        ],
        'generationConfig': {
          'maxOutputTokens': maxOutputTokens,
          'temperature': 0.4,
        },
      };

  String _normalizeModel(String model) {
    final trimmed = model.trim();
    if (trimmed.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(trimmed)) {
      throw const GeminiException(
        GeminiErrorKind.badRequest,
        'Enter a valid Gemini model ID.',
      );
    }
    return trimmed;
  }

  String _textFromPayload(String payload) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return '';
    final feedback = decoded['promptFeedback'];
    if (feedback is Map && feedback['blockReason'] != null) {
      throw GeminiException(
        GeminiErrorKind.blocked,
        'The prompt was blocked by Gemini (${feedback['blockReason']}).',
      );
    }
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return '';
    final first = candidates.first;
    if (first is! Map) return '';
    final content = first['content'];
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is! Map) continue;
      if (part['thought'] == true) continue;
      final text = part['text'];
      if (text is String) buffer.write(text);
    }
    return buffer.toString();
  }

  GeminiException _httpError(int status, String body) {
    final message = _errorMessage(body);
    final lower = message.toLowerCase();
    final kind = switch (status) {
      400 when lower.contains('api key') => GeminiErrorKind.auth,
      400 => GeminiErrorKind.badRequest,
      401 || 403 => GeminiErrorKind.auth,
      404 => GeminiErrorKind.notFound,
      429 => GeminiErrorKind.rateLimit,
      >= 500 => GeminiErrorKind.server,
      _ => GeminiErrorKind.badRequest,
    };
    return GeminiException(kind, message);
  }

  String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final error = decoded['error'] as Map;
        final message = error['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } catch (_) {
      // Fall through to a generic message.
    }
    return 'Gemini request failed.';
  }
}
