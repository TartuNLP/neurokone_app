import 'dart:async';
import 'package:logger/logger.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

//Adds WAVE file header and saves the audio to memory
Future<void> save(Uint8List data, String path, int sampleRate) async {
  File recordedFile = File(path);

  int channels = 1;
  int byteRate = ((16 * sampleRate * channels) / 8).round();
  int size = data.length;
  int fileSize = size + 36;

  Uint8List header = Uint8List.fromList([
    // "RIFF"
    82, 73, 70, 70,
    fileSize & 0xff,
    (fileSize >> 8) & 0xff,
    (fileSize >> 16) & 0xff,
    (fileSize >> 24) & 0xff,
    // WAVE
    87, 65, 86, 69,
    // fmt
    102, 109, 116, 32,
    // fmt chunk size 16
    16, 0, 0, 0,
    // Type of format
    1, 0,
    // One channel
    channels, 0,
    // Sample rate
    sampleRate & 0xff,
    (sampleRate >> 8) & 0xff,
    (sampleRate >> 16) & 0xff,
    (sampleRate >> 24) & 0xff,
    // Byte rate
    byteRate & 0xff,
    (byteRate >> 8) & 0xff,
    (byteRate >> 16) & 0xff,
    (byteRate >> 24) & 0xff,
    // Uhm
    ((16 * channels) / 8).round(), 0,
    // bitsize
    16, 0,
    // "data"
    100, 97, 116, 97,
    size & 0xff,
    (size >> 8) & 0xff,
    (size >> 16) & 0xff,
    (size >> 24) & 0xff,
    ...data
  ]);
  await recordedFile.writeAsBytes(header, flush: true);
}

class TtsPlayer {
  Logger logger = Logger();
  AudioPlayer player = AudioPlayer();
  DateTime lastStart = DateTime.now();
  int previusDurationInMs = 0;
  int delayInMs = 100;
  int sampleRate = 22050;
  int coeff = 32768;

  //Converts all float values to the int16 range
  List<int> _convertFloatTo16BitSigned(List<double> pcmDouble) {
    List<int> out = [];
    for (double value in pcmDouble) {
      double newValue = (value * coeff);
      int newInt = newValue.round();
      out.add(newInt);
    }
    return out;
  }

  //Converts the predicted bytes, saves the audio file, waits until the last
  //audio has finished playing and then plays the current audio from memory.
  //The old implementation spun in `while {...continue;}` loops with no await,
  //which blocked the UI isolate at 100% CPU for the whole clip duration.
  playAudio(String sentence, List<double> bytes, int index) async {
    logger.d('Playing audio clip $index (${bytes.length} samples)');
    String filePath =
        '${(await getTemporaryDirectory()).toString().split('\'')[1]}/tempAudio$index.wav';
    List<int> intBytes = _convertFloatTo16BitSigned(bytes);
    Int16List intList = Int16List.fromList(intBytes);
    Uint8List playableBytes = intList.buffer
        .asUint8List(intList.offsetInBytes, intList.lengthInBytes);

    final DateTime readyAt =
        lastStart.add(Duration(milliseconds: previusDurationInMs + delayInMs));
    final Duration untilReady = readyAt.difference(DateTime.now());
    if (untilReady > Duration.zero) {
      await Future.delayed(untilReady);
    }
    await save(playableBytes, filePath, 22050);
    if (player.state == PlayerState.playing) {
      // Wait for the completion event, but never longer than the previous
      // clip should still take (same safety margin as before).
      final Duration grace = lastStart
          .add(Duration(milliseconds: previusDurationInMs + 200))
          .difference(DateTime.now());
      if (grace > Duration.zero) {
        // No `onTimeout: () {}` here: onPlayerComplete is a Stream<void>
        // statically but a Stream<AudioEvent> at runtime, so the covariant
        // check rejects a `() => Null` callback the moment timeout() is
        // called. That threw whenever the next clip was ready while the
        // previous one was still playing and cut long text off after the
        // 2nd sentence (shipped in 1.9.2 and 1.9.3).
        try {
          await player.onPlayerComplete.first.timeout(grace);
        } on TimeoutException catch (_) {
          // Completion never arrived within the grace period; play anyway.
        }
      }
    }
    previusDurationInMs = (intList.length * 1000 / sampleRate).ceil();
    lastStart = DateTime.now();
    await player.play(DeviceFileSource(filePath));
    logger.d("Audio playing.");
  }

  bool isPlaying() {
    return player.state == PlayerState.playing;
  }

  stopAudio() async {
    await player.stop();
    player.audioCache.clearAll();
  }

  dispose() {
    player.dispose();
  }
}
