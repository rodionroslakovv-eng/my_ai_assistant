import 'package:speech_to_text/speech_to_text.dart';

/// Голосовой ввод: распознавание речи в текст (Advanced: «Голосовой помощник»).
abstract class VoiceInput {
  /// Начать запись. [onText] вызывается с частичным и итоговым текстом.
  /// Возвращает `false`, если распознавание недоступно или нет разрешения.
  Future<bool> start(void Function(String text, bool isFinal) onText);
  Future<void> stop();
  bool get isListening;
}

class SpeechVoiceInput implements VoiceInput {
  final SpeechToText _speech = SpeechToText();
  bool _ready = false;

  @override
  bool get isListening => _speech.isListening;

  @override
  Future<bool> start(void Function(String text, bool isFinal) onText) async {
    if (!_ready) {
      _ready = await _speech.initialize();
    }
    if (!_ready) return false;
    await _speech.listen(
      localeId: 'ru_RU',
      listenOptions: SpeechListenOptions(partialResults: true),
      onResult: (r) => onText(r.recognizedWords, r.finalResult),
    );
    return true;
  }

  @override
  Future<void> stop() => _speech.stop();
}
