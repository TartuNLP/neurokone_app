import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

/// Text normalisation on the platform side: nknorm (native/), a C++ port of
/// TartuNLP's tts_preprocess_et — the preprocessing the models were trained
/// with — shared with the system TTS engines (Android: MainActivity and
/// TextPipeline.java; iOS: AppDelegate and apple/Shared/TextPipeline.swift).
///
/// Every call returns null when it is unavailable (no handler on this
/// platform, or the library failed to load), and the caller falls back to
/// the Dart [Preprocessor]. Never log the text.
class NativeText {
  static const MethodChannel _channel = MethodChannel(
    'ee.ut.cs.nlp.neurokone/text',
  );
  final Logger logger = Logger();
  bool _unavailable = false;

  /// The sentences of [text] as EstNLTK splits them (no break after "dr.",
  /// initials, ordinals or dates), or null when nknorm is unavailable.
  Future<List<String>?> split(String text) async {
    final List<String>? sentences = await _call('split', text);
    if (sentences == null) _unavailable = true;
    return sentences;
  }

  /// Model-ready text for one sentence from [split], one string per
  /// inference (sentences too long for one inference are split into clauses
  /// after normalising). [durationScale] is the model's speed_ratio input
  /// (1 / speed): slower speech fits fewer characters into one inference.
  Future<List<String>?> modelInputs(
    String sentence, {
    double durationScale = 1,
  }) => _call('modelInputs', sentence, durationScale);

  Future<List<String>?> _call(
    String method,
    String text, [
    double durationScale = 1,
  ]) async {
    if (_unavailable) return null;
    try {
      return await _channel.invokeListMethod<String>(method, {
        'text': text,
        'durationScale': durationScale,
      });
    } on MissingPluginException {
      _unavailable = true;
      return null;
    } on PlatformException catch (e) {
      logger.w('Native text processing failed: ${e.code}');
      return null;
    }
  }
}
