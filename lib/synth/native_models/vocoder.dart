import 'dart:math' as math;
import 'dart:typed_data';

import 'tfmodel.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// HiFi-GAN in overlapping 160-frame context windows, as in
/// apple/Shared/Synthesizer.swift, VocoderModel.java and tools/models/
/// common.py vocode_chunked. Memory stays that of one window however long the
/// sentence is (vocoding a sentence whole grew memory by ~6 MB per
/// character), and the audio equals vocoding the whole mel at once.
class Vocoder extends TfModel {
  static const int windowFrames = 160;
  // Context dropped at each inner window edge (> HiFi-GAN's ±12 frames).
  static const int contextFrames = 16;
  static const int samplesPerFrame = 256;

  Vocoder(super.TAG);

  /// [spectrogram] is FastSpeech2's [1][frames][80] output; returns the audio
  /// samples. Each window keeps only the frames at least [contextFrames] from
  /// its inner edges (the first starts at frame 0, the last ends at the mel's
  /// end), so every kept frame has the context it has in one-shot vocoding.
  /// A mel of up to one window runs as it is.
  List<double> getAudio(List spectrogram) {
    final List frames = spectrogram[0] as List;
    final int n = frames.length;
    if (n == 0) return <double>[];
    if (n <= windowFrames) return _run(frames);
    final Float32List audio = Float32List(n * samplesPerFrame);
    int kept = 0;
    while (kept < n) {
      final int start = math.min(
        math.max(kept - contextFrames, 0),
        n - windowFrames,
      );
      final int end = start + windowFrames;
      final int keepEnd = end == n ? end : end - contextFrames;
      final Float32List window = _run(frames.sublist(start, end));
      audio.setRange(
        kept * samplesPerFrame,
        keepEnd * samplesPerFrame,
        window,
        (kept - start) * samplesPerFrame,
      );
      kept = keepEnd;
    }
    return audio;
  }

  Float32List _run(List frames) {
    final Tensor output = invokeModel(<Object>[
      <Object>[frames],
    ]);
    final Uint8List bytes = output.data;
    // Copy out: the tensor's memory is reused by the next window.
    return Float32List.fromList(
      bytes.buffer.asFloat32List(bytes.offsetInBytes, output.numElements()),
    );
  }
}
