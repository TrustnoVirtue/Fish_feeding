import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

class LocalAiService {
  LocalAiService({void Function(int)? onProgress}) : _onProgress = onProgress;

  static const String modelFileName =
      'Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm';
  static bool initialized = false;
  static String? initError;
  static Future<void>? _initializing;

  static final _variant = LiteRtLmModels.qwen3_0_6b.dynamicInt4;

  static const String _systemInstruction =
      'You are AquaSmart, an assistant that summarizes fish-tank telemetry for '
      'an IoT thesis demo. Be concise and factual. Never invent numbers or '
      'events; use only the data in the user message.';

  final void Function(int)? _onProgress;

  static Future<void> initialize() async {
    try {
      await FlutterEdgeAi.initialize(
        inferenceEngines: const [LiteRtLmEngine()],
      );
      initialized = true;
      initError = null;
    } catch (error) {
      initError = error.toString();
    }
  }

  /// Initializes the on-device runtime once, on first use (not at startup).
  static Future<void> ensureInitialized() {
    if (initialized) return Future<void>.value();
    return _initializing ??= initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<bool> isModelInstalled() =>
      FlutterEdgeAi.isModelInstalled(modelFileName);

  Future<void> installModel({CancelToken? cancelToken}) async {
    var builder = FlutterEdgeAi.installModelFromCatalog(
      _variant,
      foreground: true,
    );
    if (cancelToken != null) {
      builder = builder.withCancelToken(cancelToken);
    }
    await builder
        .withProgress((progress) => _onProgress?.call(progress))
        .install();
  }

  Future<String> summarize(
    String prompt, {
    void Function(String)? onToken,
  }) async {
    final model = await _openModel();
    InferenceChat? chat;
    try {
      chat = await model.openChat(
        enableThinking: false,
        maxOutputTokens: 700,
        systemInstruction: _systemInstruction,
      );
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
      final buffer = StringBuffer();
      await for (final chunk in chat.generateChatResponseAsync()) {
        if (chunk is TextResponse) {
          buffer.write(chunk.token);
          onToken?.call(chunk.token);
        }
      }
      return buffer.toString().trim();
    } finally {
      try {
        await chat?.close();
      } finally {
        await model.close();
      }
    }
  }

  Future<InferenceModel> _openModel() async {
    try {
      return await FlutterEdgeAi.getActiveModel(
        defaults: _variant.runtimeDefaults,
      );
    } catch (_) {
      return await FlutterEdgeAi.getActiveModel(
        maxTokens: 4096,
        preferredBackend: PreferredBackend.cpu,
      );
    }
  }
}
