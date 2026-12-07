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

  //Text preprocessing, models' inference and playing of the resulting audio
  //Saves maximum of 3 audio files to memory. Returns how long the clip that
  //just started playing lasts, or null when none did: the input has no
  //letters to say, or playback was stopped meanwhile.
  Future<Duration?> nativeTextToSpeech(
      String sentence, int voiceId, double invertedSpeed,
      {bool Function()? cancelled}) async {
    if (!_letter.hasMatch(sentence)) return null;
    double speed = 1.0 / invertedSpeed;
    List output = encoder.textToIds(sentence);
    if (output.isEmpty) return null;
    logger.d('Input ids length: ${output.length}');
    output = await _synth.getMelSpectrogram(output, voiceId, speed);
    logger.d('Spectrogram shape: ${[output[0].length, output[0][0].length]}');
    final List<double> audioBytes = _vocoder.getAudio(output);
    logger.d('Audio length: ${audioBytes.length}');
    final bool started;
    try {
      started = await audioPlayer.playAudio(sentence, audioBytes, fileId,
          cancelled: cancelled);
    } on FileSystemException {
      rethrow;
    } catch (_) {
      throw const TtsException(TtsFailure.audio);
    }
    if (fileId >= 2) {
      fileId = 0;
    } else {
      fileId++;
    }
    if (!started) return null;
    return Duration(
      microseconds: audioBytes.length * 1000000 ~/ audioPlayer.sampleRate,
    );
  }
}
