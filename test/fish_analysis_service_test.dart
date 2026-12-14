import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thesis_app_fish/models/fish_analysis.dart';
import 'package:thesis_app_fish/services/api_key_store.dart';
import 'package:thesis_app_fish/services/fish_analysis_service.dart';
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
  test('fish prompt demands visible evidence and uncertainty', () {
    expect(FishPrompt.analyze, contains('Fish visible'));
    expect(FishPrompt.analyze, contains('species uncertain'));
    expect(FishPrompt.analyze, contains('Do not diagnose disease'));
    expect(FishPrompt.systemInstruction, contains('Never invent fish'));
  });

  test('sends the frame inline and uses the fish system instruction', () async {
    late http.Request captured;
    final service = GeminiService(
      keyStore: _MemoryKeyStore('test-key'),
      client: MockClient((request) async {
        captured = request;
        return http.Response(_okBody('One fish is visible.'), 200);
      }),
    );
    final analyzer = GeminiFishAnalyzer(gemini: service);
    final bytes = Uint8List.fromList([10, 20, 30, 40]);

    final result = await analyzer.analyze(
      bytes,
      model: 'gemini-3.5-flash-lite',
      now: DateTime(2026, 12, 14, 10),
    );

    expect(result.text, 'One fish is visible.');
    expect(result.model, 'gemini-3.5-flash-lite');
    expect(result.analyzedAt, DateTime(2026, 12, 14, 10));

    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    final contents = body['contents'] as List;
    final parts = (contents.first as Map)['parts'] as List;
    final imagePart = parts.first as Map;
    final inline = imagePart['inline_data'] as Map;
    expect(inline['mime_type'], 'image/jpeg');
    expect(inline['data'], base64Encode(bytes));
    expect((parts.last as Map)['text'], FishPrompt.analyze);

    final system = body['systemInstruction'] as Map;
    final systemParts = system['parts'] as List;
    expect(
      (systemParts.first as Map)['text'],
      FishPrompt.systemInstruction,
    );
    expect(captured.url.path, contains('gemini-3.5-flash-lite'));
  });

  test('reports a missing key before sending a frame', () async {
    var called = false;
    final service = GeminiService(
      keyStore: _MemoryKeyStore(),
      client: MockClient((_) async {
        called = true;
        return http.Response(_okBody('nope'), 200);
      }),
    );
    final analyzer = GeminiFishAnalyzer(gemini: service);

    expect(await analyzer.hasKey(), isFalse);
    await expectLater(
      analyzer.analyze(Uint8List.fromList([1]), model: 'gemini-test'),
      throwsA(
        isA<GeminiException>()
            .having((e) => e.kind, 'kind', GeminiErrorKind.missingKey),
      ),
    );
    expect(called, isFalse);
  });

  test('FishAnalysis round-trips through JSON and rejects bad data', () {
    final analysis = FishAnalysis(
      text: 'Two fish are visible.',
      analyzedAt: DateTime(2026, 12, 14, 10),
      model: 'gemini-test',
    );

    final decoded = FishAnalysis.fromJson(analysis.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.text, analysis.text);
    expect(decoded.analyzedAt, analysis.analyzedAt);
    expect(decoded.model, analysis.model);
    expect(
      FishAnalysis.fromJson({'text': '', 'analyzed_at': 'bad'}),
      isNull,
    );
    expect(FishAnalysis.fromJson('not a map'), isNull);
  });
}
