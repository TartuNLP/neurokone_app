import 'dart:async';
import 'package:logger/logger.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:path_provider/path_provider.dart';

/// Writes 16-bit mono PCM [data] to [path] as a WAV file.
Future<void> save(Uint8List data, String path, int sampleRate) async {
  const int channels = 1;
  const int bytesPerSample = 2;
  final ByteData header = ByteData(44);
  void tag(int at, String text) {
    for (int k = 0; k < 4; k++) {
      header.setUint8(at + k, text.codeUnitAt(k));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + data.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little); // fmt chunk size
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * channels * bytesPerSample, Endian.little);
  header.setUint16(32, channels * bytesPerSample, Endian.little);
  header.setUint16(34, 16, Endian.little); // bits per sample
  tag(36, 'data');
  header.setUint32(40, data.length, Endian.little);
  final BytesBuilder file = BytesBuilder(copy: false)
    ..add(header.buffer.asUint8List())
    ..add(data);
  await File(path).writeAsBytes(file.takeBytes(), flush: true);
}

class TtsPlayer {
  /// How long a clip may take to start. A local WAV is ready in well under a
  /// second; audioplayers itself would wait 30 s.
  static const Duration startTimeout = Duration(seconds: 5);

  Logger logger = Logger();
  AudioPlayer player = AudioPlayer();
  DateTime lastStart = DateTime.now();
  int previusDurationInMs = 0;
  int delayInMs = 100;
  int sampleRate = 22050;
  int coeff = 32768;
  Completer<void> _stop = Completer<void>();
  Future<void> _configured = Future<void>.value();

  TtsPlayer() {
    // On iOS, audioplayers' default release mode (`release`) resets the
    // player a moment after a clip ends: it seeks the finished item to 0 and
    // releases the player when that seek completes. When the next clip's
    // source is set in between, which happens whenever playAudio is waiting
    // for the completion event, the reset throws it away, `prepared` never
    // comes and play() hangs: reading stopped after the first or second
    // sentence. With `stop` the player keeps the finished item until the
    // next source replaces it. That source must be a different file, or iOS
    // plays the item it still has; NativeTts uses three files in turn.
    // Android releases synchronously before it reports completion, so it
    // keeps the default.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      _configured =
          player.setReleaseMode(ReleaseMode.stop).catchError((Object e) {
        logger.w('Setting the release mode failed: ${e.runtimeType}');
      });
    }
  }

  /// Starts an utterance with a stop signal of its own. (Each clip listens
  /// for it, so one that never fires must not outlive its utterance.)
  void begin() {
    _stop = Completer<void>();
  }

  bool get stopped => _stop.isCompleted;

  /// The model's samples as 16-bit PCM bytes, clipped to the int16 range
  /// (a sample past it used to wrap around into a click).
  Uint8List pcm16(List<double> samples) {
    final Int16List out = Int16List(samples.length);
    for (int i = 0; i < samples.length; i++) {
      out[i] = (samples[i] * coeff).round().clamp(-32768, 32767);
    }
    return out.buffer.asUint8List(out.offsetInBytes, out.lengthInBytes);
  }

  //Converts the predicted bytes, saves the audio file, waits until the last
  //audio has finished playing and then plays the current audio from memory.
  //The old implementation spun in `while {...continue;}` loops with no await,
  //which blocked the UI isolate at 100% CPU for the whole clip duration.
  //Returns false, without playing, when stopAudio came first. Throws a
  //TimeoutException when the clip does not start within [startTimeout].
  Future<bool> playAudio(String sentence, List<double> bytes, int index,
      {bool Function()? cancelled}) async {
    logger.d('Playing audio clip $index (${bytes.length} samples)');
    await _configured;
    String filePath =
        '${(await getTemporaryDirectory()).toString().split('\'')[1]}/tempAudio$index.wav';
    final Uint8List playableBytes = pcm16(bytes);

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
    // Peata may have come while this clip was synthesized or waited.
    if (stopped || (cancelled?.call() ?? false)) return false;
    previusDurationInMs = (bytes.length * 1000 / sampleRate).ceil();
    lastStart = DateTime.now();
    // Peata ends the wait at once, and a clip that never gets ready fails
    // the utterance instead of holding it silently.
    final Future<void> playing = player.play(DeviceFileSource(filePath));
    final bool started;
    try {
      started = await Future.any<bool>([
        playing.then((_) => true),
        _stop.future.then((_) => false),
      ]).timeout(startTimeout);
    } on TimeoutException {
      logger.w('Audio clip $index did not start within $startTimeout');
      rethrow;
    }
    if (!started) return false;
    logger.d("Audio playing.");
    return true;
  }

  /// Completes when the last clip has finished playing, or stopAudio came.
  Future<void> waitUntilDone() async {
    if (player.state != PlayerState.playing) return;
    final Duration left = lastStart
        .add(Duration(milliseconds: previusDurationInMs + 300))
        .difference(DateTime.now());
    if (left <= Duration.zero) return;
    try {
      await Future.any<void>([player.onPlayerComplete.first, _stop.future])
          .timeout(left);
    } on TimeoutException catch (_) {
      // The completion event never came; the clip is over by now anyway.
    }
  }

  bool isPlaying() {
    return player.state == PlayerState.playing;
  }

  stopAudio() async {
    if (!_stop.isCompleted) _stop.complete();
    await player.stop();
    player.audioCache.clearAll();
  }

  dispose() {
    player.dispose();
  }
}
