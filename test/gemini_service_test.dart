import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thesis_app_fish/services/api_key_store.dart';
import 'package:thesis_app_fish/services/gemini_service.dart';

class _MemoryKeyStore implements ApiKeyStore {
  _MemoryKeyStore([this.key]);

  String? key;

  @override
  Future<String?> readGeminiKey() async => key;

  @override
  Future<void> writeGeminiKey(String value) async => key = value;

  @override
  Future<void> deleteGeminiKey() async => key = null;
}

String _okBody(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    });

void main() {
  test('sends the key in a header and the prompt in the body', () async {
    late http.Request captured;
    final service = GeminiService(
      keyStore: _MemoryKeyStore('test-key'),
      client: MockClient((request) async {
        captured = request;
        return http.Response(_okBody('Hello tank'), 200);
      }),
    );

    final text = await service.generate(
      'Summarize this',
      model: 'gemini-3.5-flash-lite',
    );

    expect(text, 'Hello tank');
    expect(captured.headers['x-goog-api-key'], 'test-key');
    expect(
      captured.url.path,
      '/v1beta/models/gemini-3.5-flash-lite:generateContent',
    );
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    final contents = body['contents'] as List;
    final parts = (contents.first as Map)['parts'] as List;
    expect((parts.first as Map)['text'], 'Summarize this');
    final system = body['systemInstruction'] as Map;
    final systemParts = system['parts'] as List;
    expect((systemParts.first as Map)['text'], contains('AquaSmart'));
  });

  test('a missing key fails before any request is sent', () async {
    var called = false;
    final service = GeminiService(
      keyStore: _MemoryKeyStore(),
      client: MockClient((_) async {
        called = true;
        return http.Response(_okBody('nope'), 200);
      }),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.missingKey),
      ),
    );
    expect(called, isFalse);
  });

  test('streams SSE chunks and skips thought parts', () async {
    late http.Request captured;
    final stream = [
      'data: {"candidates":[{"content":{"parts":[{"text":"Hello "}]}}]}\n\n',
      'data: {"candidates":[{"content":{"parts":[{"thought":true,"text":"hidden"},{"text":"tank"}]}}]}\n\n',
    ].join();
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient((request) async {
        captured = request;
        return http.Response(stream, 200);
      }),
    );

    final tokens = <String>[];
    final text = await service.generateStream(
      'hi',
      model: 'gemini-3.5-flash-lite',
      onToken: tokens.add,
    );

    expect(text, 'Hello tank');
    expect(tokens, ['Hello ', 'tank']);
    expect(
      captured.url.path,
      '/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent',
    );
    expect(captured.url.queryParameters['alt'], 'sse');
  });

  test('maps an invalid key response to auth', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('bad-key'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'API key not valid. Please pass a valid API key.'},
          }),
          400,
        ),
      ),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.auth)
            .having((e) => e.message, 'message', isNot(contains('bad-key'))),
      ),
    );
  });

  test('maps quota errors to rateLimit', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'Quota exceeded.'},
          }),
          429,
        ),
      ),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.rateLimit),
      ),
    );
  });

  test('maps unknown models to notFound', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'Model not found.'},
          }),
          404,
        ),
      ),
    );

    await expectLater(
      service.generate('hi', model: 'not-a-model'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.notFound),
      ),
    );
  });

  test('times out without hanging', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      timeout: const Duration(milliseconds: 20),
      client: MockClient((_) => Completer<http.Response>().future),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.timeout),
      ),
    );
  });

  test('maps connection failures to network', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient((_) async => throw http.ClientException('offline')),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.network),
      ),
    );
  });

  test('rejects an empty response', () async {
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient((_) async => http.Response('{"candidates":[]}', 200)),
    );

    await expectLater(
      service.generate('hi', model: 'gemini-3.5-flash-lite'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.empty),
      ),
    );
  });

  test('rejects an unsafe model id without calling the API', () async {
    var called = false;
    final service = GeminiService(
      keyStore: _MemoryKeyStore('k'),
      client: MockClient((_) async {
        called = true;
        return http.Response(_okBody('nope'), 200);
      }),
    );

    await expectLater(
      service.generate('hi', model: '../models/gemini-pro'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.badRequest),
      ),
    );
    expect(called, isFalse);
  });
}
