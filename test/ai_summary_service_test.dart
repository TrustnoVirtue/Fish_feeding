import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thesis_app_fish/services/ai_summary_service.dart';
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

Future<String> _fakeQwen(
  String prompt, {
  void Function(String)? onToken,
}) async {
  onToken?.call('Qwen answer');
  return 'Qwen answer';
}

http.Client _okClient(String text) => MockClient(
      (_) async => http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': text},
                ],
              },
            },
          ],
        }),
        200,
      ),
    );

http.Client _errorClient(int status, String message) => MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {'message': message},
        }),
        status,
      ),
    );

AiSummaryService _service({
  String? key = 'key',
  http.Client? client,
  QwenStatus qwen = QwenStatus.ready,
  Future<String> Function(String, {void Function(String)? onToken})?
      qwenSummarize,
}) {
  return AiSummaryService(
    gemini: GeminiService(
      keyStore: _MemoryKeyStore(key),
      client: client ?? _okClient('Gemini answer'),
    ),
    qwenStatus: () async => qwen,
    qwenSummarize: qwenSummarize ?? _fakeQwen,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('uses Gemini when a key is saved and Gemini is selected', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final result = await _service().summarize('prompt');

    expect(result.provider, AiProvider.gemini);
    expect(result.text, 'Gemini answer');
    expect(result.fellBack, isFalse);
  });

  test('falls back to Qwen when the Gemini key is missing', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final result = await _service(key: null).summarize('prompt');

    expect(result.provider, AiProvider.qwen);
    expect(result.text, 'Qwen answer');
    expect(result.fellBack, isTrue);
  });

  test('falls back to Qwen when Gemini is unreachable', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );
    final result = await _service(client: client).summarize('prompt');

    expect(result.provider, AiProvider.qwen);
    expect(result.fellBack, isTrue);
  });

  test('does not fall back on an auth error', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    var qwenCalled = false;
    final service = _service(
      client: _errorClient(401, 'API key not valid'),
      qwenSummarize: (prompt, {onToken}) async {
        qwenCalled = true;
        return 'Qwen answer';
      },
    );

    await expectLater(
      service.summarize('prompt'),
      throwsA(isA<AiSummaryException>()),
    );
    expect(qwenCalled, isFalse);
  });

  test('does not fall back when the Gemini quota is exhausted', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final service = _service(client: _errorClient(429, 'Quota exceeded'));

    await expectLater(
      service.summarize('prompt'),
      throwsA(isA<AiSummaryException>()),
    );
  });

  test('explains when neither provider is available', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final service = _service(key: null, qwen: QwenStatus.missing);

    await expectLater(
      service.summarize('prompt'),
      throwsA(
        isA<AiSummaryException>()
            .having((e) => e.openSettings, 'openSettings', isTrue),
      ),
    );
  });

  test('restarts the streamed text before a fallback answer', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final events = <String>[];
    final client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );
    final service = _service(
      client: client,
      qwenSummarize: (prompt, {onToken}) async {
        events.add('qwen');
        return 'Qwen answer';
      },
    );

    await service.summarize(
      'prompt',
      onToken: (_) {},
      onRestart: () => events.add('restart'),
    );

    expect(events, ['restart', 'qwen']);
  });

  test('reads Qwen directly when it is the selected provider', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'qwen'});
    final result = await _service(client: _errorClient(500, 'unused'))
        .summarize('prompt');

    expect(result.provider, AiProvider.qwen);
    expect(result.text, 'Qwen answer');
  });

  test('readiness reports a missing Qwen download', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'qwen'});
    final readiness = await _service(qwen: QwenStatus.missing).checkReadiness();

    expect(readiness.readiness, AiReadiness.needsQwenDownload);
  });

  test('readiness reports a missing Gemini key', () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final readiness = await _service(key: null, qwen: QwenStatus.missing)
        .checkReadiness();

    expect(readiness.readiness, AiReadiness.needsGeminiKey);
  });

  test('readiness stays ready when Qwen can cover a missing Gemini key',
      () async {
    SharedPreferences.setMockInitialValues({'ai_provider': 'gemini'});
    final readiness = await _service(key: null, qwen: QwenStatus.ready)
        .checkReadiness();

    expect(readiness.readiness, AiReadiness.ready);
    expect(readiness.message, isNotNull);
  });
}
