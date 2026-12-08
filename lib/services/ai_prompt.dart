/// Instructions shared by every summary provider so switching models does not
/// change the assistant's behaviour or honesty about missing data.
class AiPrompt {
  const AiPrompt._();

  static const String systemInstruction =
      'You are AquaSmart, an assistant that summarizes fish-tank telemetry for '
      'an IoT thesis demo. Be concise and factual. Never invent numbers or '
      'events; use only the data in the user message.';
}
