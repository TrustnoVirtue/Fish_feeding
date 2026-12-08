import 'app_preferences.dart';
import 'gemini_service.dart';
import 'local_ai_service.dart';

enum AiProvider {
  qwen('qwen', 'On-device Qwen'),
  gemini('gemini', 'Gemini cloud');

  const AiProvider(this.id, this.label);

  final String id;
  final String label;

  static AiProvider fromId(String? id) => id == gemini.id ? gemini : qwen;
}

enum QwenStatus { ready, missing, unavailable }

enum AiReadiness {
  ready,
  needsQwenDownload,
  needsGeminiKey,
  qwenUnavailable,
}

class AiReadinessResult {
  const AiReadinessResult(this.provider, this.readiness, {this.message});

  final AiProvider provider;
  final AiReadiness readiness;
  final String? message;
}

class AiSummaryResult {
  const AiSummaryResult({
    required this.text,
    required this.provider,
    this.fellBack = false,
    this.fallbackReason,
  });

  final String text;
  final AiProvider provider;
  final bool fellBack;
  final String? fallbackReason;
}

class AiSummaryException implements Exception {
  const AiSummaryException(this.message, {this.openSettings = false});

  final String message;
  final bool openSettings;

  @override
  String toString() => message;
}

/// Chooses between the on-device Qwen model and the Gemini API, falling back to
/// Qwen only when Gemini is unreachable or has no key.
class AiSummaryService {
  AiSummaryService({
    GeminiService? gemini,
    Future<QwenStatus> Function()? qwenStatus,
    Future<String> Function(
      String prompt, {
      void Function(String)? onToken,
    })? qwenSummarize,
  })  : _gemini = gemini ?? GeminiService(),
        _qwenStatus = qwenStatus ?? _defaultQwenStatus,
        _qwenSummarize = qwenSummarize ?? _defaultQwenSummarize;

  final GeminiService _gemini;
  final Future<QwenStatus> Function() _qwenStatus;
  final Future<String> Function(
    String prompt, {
    void Function(String)? onToken,
  }) _qwenSummarize;

  Future<AiProvider> selectedProvider() async {
    try {
      return AiProvider.fromId(await AppPreferences.aiProvider());
    } catch (_) {
      return AiProvider.qwen;
    }
  }

  Future<AiReadinessResult> checkReadiness() async {
    final provider = await selectedProvider();
    if (provider == AiProvider.gemini) {
      var hasKey = false;
      try {
        hasKey = await _gemini.hasKey();
      } catch (_) {
        hasKey = false;
      }
      if (hasKey) {
        return const AiReadinessResult(
          AiProvider.gemini,
          AiReadiness.ready,
        );
      }
      if (await _qwenStatus() == QwenStatus.ready) {
        return const AiReadinessResult(
          AiProvider.gemini,
          AiReadiness.ready,
          message: 'Qwen will answer if Gemini is unavailable.',
        );
      }
      return const AiReadinessResult(
        AiProvider.gemini,
        AiReadiness.needsGeminiKey,
      );
    }
    return switch (await _qwenStatus()) {
      QwenStatus.ready =>
        const AiReadinessResult(AiProvider.qwen, AiReadiness.ready),
      QwenStatus.missing => const AiReadinessResult(
          AiProvider.qwen,
          AiReadiness.needsQwenDownload,
        ),
      QwenStatus.unavailable => AiReadinessResult(
          AiProvider.qwen,
          AiReadiness.qwenUnavailable,
          message: LocalAiService.initError,
        ),
    };
  }

  Future<AiSummaryResult> summarize(
    String prompt, {
    void Function(String)? onToken,
    void Function()? onRestart,
  }) async {
    final provider = await selectedProvider();
    if (provider == AiProvider.gemini) {
      return _summarizeWithGemini(
        prompt,
        onToken: onToken,
        onRestart: onRestart,
      );
    }
    return _summarizeWithQwen(prompt, onToken: onToken);
  }

  Future<AiSummaryResult> _summarizeWithGemini(
    String prompt, {
    void Function(String)? onToken,
    void Function()? onRestart,
  }) async {
    final model = await _geminiModel();
    try {
      final text = onToken == null
          ? await _gemini.generate(prompt, model: model)
          : await _gemini.generateStream(
              prompt,
              model: model,
              onToken: onToken,
            );
      return AiSummaryResult(text: text, provider: AiProvider.gemini);
    } on GeminiException catch (error) {
      if (!_canFallBack(error.kind)) {
        throw AiSummaryException(
          error.message,
          openSettings: error.kind == GeminiErrorKind.auth ||
              error.kind == GeminiErrorKind.missingKey,
        );
      }
      if (await _qwenStatus() != QwenStatus.ready) {
        throw AiSummaryException(
          '${error.message} Qwen is not available either.',
          openSettings: error.kind == GeminiErrorKind.missingKey,
        );
      }
      onRestart?.call();
      final text = await _qwenSummarize(prompt, onToken: onToken);
      return AiSummaryResult(
        text: text,
        provider: AiProvider.qwen,
        fellBack: true,
        fallbackReason: error.message,
      );
    }
  }

  Future<AiSummaryResult> _summarizeWithQwen(
    String prompt, {
    void Function(String)? onToken,
  }) async {
    switch (await _qwenStatus()) {
      case QwenStatus.missing:
        throw const AiSummaryException(
          'Download the Qwen model in Settings.',
          openSettings: true,
        );
      case QwenStatus.unavailable:
        throw AiSummaryException(
          'AI runtime unavailable'
          '${LocalAiService.initError == null ? '' : ': ${LocalAiService.initError}'}.',
        );
      case QwenStatus.ready:
        final text = await _qwenSummarize(prompt, onToken: onToken);
        return AiSummaryResult(text: text, provider: AiProvider.qwen);
    }
  }

  Future<String> _geminiModel() async {
    try {
      return await AppPreferences.geminiModel();
    } catch (_) {
      return AppPreferences.defaultGeminiModel;
    }
  }

  bool _canFallBack(GeminiErrorKind kind) => switch (kind) {
        GeminiErrorKind.missingKey ||
        GeminiErrorKind.network ||
        GeminiErrorKind.timeout ||
        GeminiErrorKind.server =>
          true,
        _ => false,
      };

  void dispose() => _gemini.dispose();

  static Future<QwenStatus> _defaultQwenStatus() async {
    await LocalAiService.ensureInitialized();
    if (!LocalAiService.initialized) return QwenStatus.unavailable;
    try {
      final installed = await LocalAiService().isModelInstalled();
      return installed ? QwenStatus.ready : QwenStatus.missing;
    } catch (_) {
      return QwenStatus.unavailable;
    }
  }

  static Future<String> _defaultQwenSummarize(
    String prompt, {
    void Function(String)? onToken,
  }) {
    return LocalAiService().summarize(prompt, onToken: onToken);
  }
}
