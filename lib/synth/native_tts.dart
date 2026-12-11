import 'dart:io';

import 'package:logger/logger.dart';
import 'package:neurokone/synth/tts_failure.dart';
import 'package:neurokone/synth/text_encoder.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:neurokone/synth/native_models/fastspeech.dart';
import 'package:neurokone/synth/native_models/vocoder.dart';
import 'package:neurokone/synth/audio_player.dart';

class NativeTts {
  Logger logger = Logger();
  //Processes the text before input to the model.
  final Encoder encoder = Encoder();
  //Model that synthesizes mel spectrogram from processed text.
  late final FastSpeech _synth;
  //Model that predicts audio waves from mel spectrogram.
  late final Vocoder _vocoder;
  //Plays the predicted audio.
  TtsPlayer audioPlayer = TtsPlayer();

  int fileId = 0;

  NativeTts() {
    _synth = FastSpeech(vars.synthModel);
    _vocoder = Vocoder(vars.vocModel);
  }

  /// Completes when both models are loaded; fails with [TtsFailure.modelLoad].
  Future<void> get ready => Future.wait([_synth.ready, _vocoder.ready]);

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// [input]'s audio without playing it: samples at [TtsPlayer.sampleRate],
  /// or null when it has no letters to say.
  Future<List<double>?> render(String input, int voiceId, double speed) async {
    if (!_letter.hasMatch(input)) return null;
    List output = encoder.textToIds(input);
    if (output.isEmpty) return null;
    // The model takes a duration multiplier: 1 / speed.
    output = await _synth.getMelSpectrogram(output, voiceId, 1.0 / speed);
    return _vocoder.getAudio(output);
  }

  //Text preprocessing, models' inference and playing of the resulting audio
  //Saves maximum of 3 audio files to memory. Returns how long the clip that
  //just started playing lasts, or null when none did: the input has no
  //letters to say, or playback was stopped meanwhile.
  Future<Duration?> nativeTextToSpeech(
      String sentence, int voiceId, double speed,
      {bool Function()? cancelled}) async {
    final List<double>? audioBytes = await render(sentence, voiceId, speed);
    if (audioBytes == null) return null;
    // Three files in turn: the next clip never overwrites the one playing,
    // and no clip reuses the file of the one before it (TtsPlayer relies on
    // that on iOS). The turn moves on even when a clip fails.
    final int slot = fileId;
    fileId = (fileId + 1) % 3;
    final bool started;
    try {
      started = await audioPlayer.playAudio(sentence, audioBytes, slot,
          cancelled: cancelled);
    } on FileSystemException {
      rethrow;
    } catch (_) {
      throw const TtsException(TtsFailure.audio);
    }
    if (!started) return null;
    return Duration(
      microseconds: audioBytes.length * 1000000 ~/ audioPlayer.sampleRate,
    );
  }
}
