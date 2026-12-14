import 'dart:typed_data';

import '../models/fish_analysis.dart';
import 'gemini_service.dart';

class FishPrompt {
  const FishPrompt._();

  static const String systemInstruction =
      'You are AquaSmart, a careful aquarium observer. Describe only what is '
      'visible in the supplied camera frame. Never invent fish, symptoms or '
      'water chemistry. Be honest about blur, glare and uncertainty.';

  static const String analyze = '''
Analyze this single frame from an aquarium camera.

Report these short sections:
1. Fish visible: how many, their approximate size, colour and body shape. Name a species only when it is distinctive; otherwise say "species uncertain".
2. Behaviour and health: activity level and any clearly visible signs such as surface gasping, clamped fins, unusual spots, lesions or buoyancy problems. Write "none visible" when the frame does not show them.
3. Water and tank: clarity, algae tint, bubbles, reflections or visible equipment.
4. Recommended actions: at most three short actions based only on what is visible. If the frame is dark, blurry, obstructed or empty, say so and ask for a clearer view.

Do not diagnose disease with certainty. Do not comment on sensors or
temperature because no sensor data is supplied. Keep the whole answer under
160 words.
''';
}

abstract class FishAnalyzer {
  Future<bool> hasKey();

  Future<FishAnalysis> analyze(
    Uint8List frame, {
    required String model,
    String mimeType = 'image/jpeg',
    DateTime? now,
  });

  void dispose();
}

class GeminiFishAnalyzer implements FishAnalyzer {
  GeminiFishAnalyzer({GeminiService? gemini})
      : _gemini = gemini ?? GeminiService();

  final GeminiService _gemini;

  @override
  Future<bool> hasKey() => _gemini.hasKey();

  @override
  Future<FishAnalysis> analyze(
    Uint8List frame, {
    required String model,
    String mimeType = 'image/jpeg',
    DateTime? now,
  }) async {
    final text = await _gemini.generateWithImage(
      frame,
      mimeType: mimeType,
      prompt: FishPrompt.analyze,
      systemInstruction: FishPrompt.systemInstruction,
      model: model,
      maxOutputTokens: 600,
    );
    return FishAnalysis(
      text: text,
      analyzedAt: now ?? DateTime.now(),
      model: model,
    );
  }

  @override
  void dispose() => _gemini.dispose();
}
