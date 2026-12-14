/// Why a synthesis failed. The UI names each cause and offers the button that
/// helps (proposal B3), instead of failing silently.
enum TtsFailure {
  /// Only emoji, symbols or links: the normaliser left no words.
  nothingToRead,

  /// A model file couldn't be opened (damaged install).
  modelLoad,

  /// LiteRT couldn't allocate its tensors.
  memory,

  /// The audio player failed, for example during a phone call.
  audio,

  /// A sentence's temporary sound file couldn't be written: no space left.
  storage,

  /// System voice: the phone's engine has no Estonian.
  systemNoEstonian,

  /// System voice: the Estonian data isn't downloaded (engine error -9).
  systemDataMissing,

  /// System voice: the engine needs the internet (engine error -6 or -7).
  systemNeedsNetwork,

  /// System voice: the engine stopped responding (engine error -4).
  systemNotResponding,

  /// Anything else; [TtsException.code] says what, for bug reports.
  other,
}

class TtsException implements Exception {
  final TtsFailure failure;

  /// A short code for [TtsFailure.other]: the engine's error number, or a
  /// letter for the app's own step (I = inference, P = playback, F = file).
  final String? code;

  const TtsException(this.failure, [this.code]);

  /// Maps flutter_tts' "Error from TextToSpeech (speak) - <code>" message.
  factory TtsException.fromEngineMessage(String message) {
    final String? code = RegExp(r'(-?\d+)\s*$').firstMatch(message)?.group(1);
    switch (code) {
      case '-9':
        return const TtsException(TtsFailure.systemDataMissing);
      case '-6':
      case '-7':
        return const TtsException(TtsFailure.systemNeedsNetwork);
      case '-4':
        return const TtsException(TtsFailure.systemNotResponding);
      default:
        return TtsException(TtsFailure.other, code ?? 'S');
    }
  }

  @override
  String toString() => 'TtsException($failure${code == null ? '' : ', $code'})';
}
