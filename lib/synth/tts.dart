import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/synth/native_text.dart';
import 'package:neurokone/synth/audio_player.dart';
import 'package:neurokone/synth/native_tts.dart';
import 'package:neurokone/synth/processors.dart';
import 'package:neurokone/synth/tts_failure.dart';

/// Progress of one utterance: the part of it from [from] to [to] (fractions
/// of the whole) has just started playing and takes [duration], so a progress
/// bar can glide through it. [range] is the part of the text being read now
/// (null if unknown).
typedef TtsProgress = void Function(
    double from, double to, Duration duration, TextRange? range);

class Tts {
  final bool isIOS;
  String lang = 'et';
  String locale = 'EE';

  /////////////////////////////////////////////////////////
  // FlutterTts uses the system's text-to-speech voices.
  /////////////////////////////////////////////////////////
  // NativeTts runs the models in-app via tflite; Android
  // and iOS only. On macOS all synthesis goes through the
  // system voices provided by the EestiTtsMacOS extension,
  // so no Dart-side ML runtime is needed there.
  /////////////////////////////////////////////////////////
  NativeTts? nativeTts;
  late FlutterTts systemTts;

  // Each utterance gets a number; stopSynthesis and the next speak cancel the
  // one in progress by moving it on, so a stopped utterance can't continue
  // after a new one (a voice preview, say) has started.
  int _generation = 0;
  String engine = '';

  // The last "speak.onError" message from flutter_tts.
  String? _engineError;

  // How long the system engine may take to start speaking.
  static const Duration _engineStartTimeout = Duration(seconds: 10);

  // Estonian speech at the normal rate, for a progress estimate where the
  // engine reports none (our own engines on Android and iOS don't).
  static const double _charsPerSecond = 14;

  Logger logger = Logger();

  Tts(this.isIOS) {
    if (Platform.isAndroid || Platform.isIOS) {
      nativeTts = NativeTts();
    }
    initSystemTts();
  }

  //Loads Android system's tts engine.
  void initSystemTts() async {
    // The Android engine reads its models straight from the APK
    // (ModelAssets.java), so nothing is copied here.
    systemTts = FlutterTts();
    systemTts.setErrorHandler((message) {
      _engineError = '$message';
    });
    //Synchronizes the tts output so that an audio clip is not played until the previous one has finished.
    await systemTts.awaitSpeakCompletion(true);
  }

  Future loadSystemDefaultEngine() async {
    if (Platform.isAndroid) {
      String newEngine = await systemTts.getDefaultEngine;
      logger.d('TtsEngine:$newEngine');
      engine = newEngine;
    } else if (Platform.isIOS || Platform.isMacOS) {
      if (await systemTts.isLanguageAvailable('$lang-$locale')) {
        systemTts.setLanguage('$lang-$locale');
      }
    }
  }

  //Splits the whole text into sentences
  final SentProcessor _sentProcessor = SentProcessor();

  //Processes the text before input to the model.
  final Preprocessor _preprocessor = Preprocessor();

  //Platform-side normalisation (nknorm), preferred over the two above.
  final NativeText _nativeText = NativeText();

  /// Reads [text] aloud. Completes when it has been read, stopped, or has
  /// failed with a [TtsException]. [onStart] fires when the first audio
  /// starts; [onProgress] as each sentence starts.
  Future<void> speak(
    String text,
    double speed,
    bool isSystem,
    int? voice, {
    void Function()? onStart,
    TtsProgress? onProgress,
  }) async {
    final int id = ++_generation;
    bool cancelled() => id != _generation;
    if (Platform.isMacOS) {
      // No in-app inference on macOS: named voices come from the registered
      // EestiTtsMacOS system extension.
      await _systemSynthesis(text,
          voiceName: voice == null ? null : vars.voices[voice].getName(),
          speed: speed,
          cancelled: cancelled,
          onStart: onStart,
          onProgress: onProgress);
    } else if (isSystem) {
      await _systemSynthesis(text,
          cancelled: cancelled, onStart: onStart, onProgress: onProgress);
    } else {
      await _nativeSynthesis(
          text, speed, voice!, cancelled, onStart, onProgress);
    }
  }

  Future<void> _systemSynthesis(
    String text, {
    String? voiceName,
    double? speed,
    required bool Function() cancelled,
    void Function()? onStart,
    TtsProgress? onProgress,
  }) async {
    if (Platform.isAndroid) {
      await systemTts.setEngine(engine);
      // 1 when the engine has the language, 0 when it doesn't.
      if (await systemTts.setLanguage('$lang-$locale') != 1) {
        throw const TtsException(TtsFailure.systemNoEstonian);
      }
    }
    if (voiceName != null) {
      await systemTts.setVoice({'name': voiceName, 'locale': '$lang-$locale'});
    }
    if (speed != null) {
      // App slider is 0.5-2.0 with 1.0 = normal; flutter_tts normal is 0.5 and
      // its maximum is 1.0 (AVSpeech's, ~2x on the Mac), so 2.0 is the top.
      await systemTts.setSpeechRate(speed * 0.5);
    }
    final Completer<void> started = Completer<void>();
    systemTts.setStartHandler(() {
      if (!started.isCompleted) started.complete();
      onStart?.call();
      // Glide towards 90% over the estimated speaking time; the rest comes
      // when the engine finishes.
      final double rate = _charsPerSecond * (speed ?? 1.0);
      onProgress?.call(
        0,
        0.9,
        Duration(milliseconds: (text.length / rate * 1000).round()),
        null,
      );
    });
    // Engines that report each word as they start it (Google's does) move
    // the bar on from wherever the estimate has got to.
    systemTts.setProgressHandler((String _, int _, int end, String _) {
      if (text.isEmpty) return;
      final double to = end / text.length;
      onProgress?.call(0, to, const Duration(milliseconds: 300), null);
    });
    _engineError = null;
    final Future<dynamic> speaking = systemTts.speak(text);
    // An engine that crashes never calls back, and speak would wait forever
    // (seen with Google's engine on Estonian). stop() releases it.
    final bool answered = await Future.any<bool>([
      started.future.then((_) => true),
      speaking.then((_) => true),
      Future<bool>.delayed(_engineStartTimeout, () => false),
    ]);
    if (!answered && !cancelled()) {
      await systemTts.stop();
      throw const TtsException(TtsFailure.systemNotResponding);
    }
    await speaking;
    final String? error = _engineError;
    if (error != null && !cancelled()) {
      throw TtsException.fromEngineMessage(error);
    }
    if (!cancelled()) {
      onProgress?.call(1, 1, const Duration(milliseconds: 200), null);
    }
  }

  Future<void> _nativeSynthesis(String text, double speed, int voice,
      bool Function() cancelled,
      void Function()? onStart, TtsProgress? onProgress) async {
    final native = nativeTts;
    if (native == null) return;
    native.audioPlayer.begin();
    try {
      await native.ready;
      // nknorm normalises whole sentences, as in training, and splits only
      // the long ones into clauses afterwards. Without it, the Dart
      // splitter and preprocessor stand in.
      final List<String>? split = await _nativeText.split(text);
      final List<String> sentences =
          split ?? _sentProcessor.splitSentences(text);
      final List<TextRange?> ranges = _locate(text, sentences);
      // Each sentence's share of the progress bar, by length.
      final int total =
          sentences.fold(0, (int sum, String s) => sum + s.length);
      int before = 0;
      int played = 0;
      for (int i = 0; i < sentences.length; i++) {
        if (cancelled()) break;
        final String sentence = sentences[i];
        final List<String> inputs =
            await _modelInputs(sentence, speed, nknorm: split != null);
        // A long sentence comes as several clauses: split its share by
        // their lengths.
        final int clauses =
            inputs.fold(0, (int sum, String s) => sum + s.length);
        int clauseBefore = 0;
        for (String input in inputs) {
          if (cancelled()) break;
          final Duration? clip = await native.nativeTextToSpeech(
              input, voice, speed,
              cancelled: cancelled);
          if (clip != null) {
            if (played++ == 0) onStart?.call();
            if (total > 0 && clauses > 0) {
              double at(int c) =>
                  (before + sentence.length * c / clauses) / total;
              onProgress?.call(at(clauseBefore),
                  at(clauseBefore + input.length), clip, ranges[i]);
            }
          }
          clauseBefore += input.length;
        }
        before += sentence.length;
      }
      if (!cancelled()) {
        await native.audioPlayer.waitUntilDone();
        if (played == 0 && !cancelled()) {
          throw const TtsException(TtsFailure.nothingToRead);
        }
        onProgress?.call(1, 1, const Duration(milliseconds: 200), null);
      }
    } on TtsException {
      rethrow;
    } on FileSystemException catch (e) {
      // ENOSPC: each sentence is written to a temporary WAV file.
      throw _fileFailure(e);
    } catch (e) {
      logger.w('In-app synthesis failed: ${e.runtimeType}');
      throw const TtsException(TtsFailure.other, 'A');
    }
  }

  /// Speaks [text] into one WAV file at [path] instead of the speaker
  /// (proposal B7): the same sentences and clauses as [speak], with the
  /// 100 ms pause playback leaves between them. In-app voices only.
  Future<void> renderToWav(
      String text, double speed, int voice, String path) async {
    final NativeTts? native = nativeTts;
    if (native == null) throw const TtsException(TtsFailure.other, 'R');
    try {
      await native.ready;
      final List<String>? split = await _nativeText.split(text);
      final List<String> sentences =
          split ?? _sentProcessor.splitSentences(text);
      final TtsPlayer player = native.audioPlayer;
      final Uint8List pause = Uint8List(player.sampleRate ~/ 10 * 2);
      final BytesBuilder pcm = BytesBuilder(copy: false);
      for (final String sentence in sentences) {
        final List<String> inputs =
            await _modelInputs(sentence, speed, nknorm: split != null);
        for (final String input in inputs) {
          final List<double>? audio = await native.render(input, voice, speed);
          if (audio == null) continue;
          if (pcm.isNotEmpty) pcm.add(pause);
          pcm.add(player.pcm16(audio));
        }
      }
      if (pcm.isEmpty) throw const TtsException(TtsFailure.nothingToRead);
      await save(pcm.takeBytes(), path, player.sampleRate);
    } on TtsException {
      rethrow;
    } on FileSystemException catch (e) {
      throw _fileFailure(e);
    } catch (e) {
      logger.w('Rendering to a file failed: ${e.runtimeType}');
      throw const TtsException(TtsFailure.other, 'R');
    }
  }

  // nknorm normalises whole sentences, as in training, and splits only the
  // long ones into clauses; without it, the Dart preprocessor stands in.
  Future<List<String>> _modelInputs(String sentence, double speed,
          {required bool nknorm}) async =>
      (nknorm
          ? await _nativeText.modelInputs(sentence, durationScale: 1 / speed)
          : null) ??
      [await _preprocessor.preprocess(sentence)];

  // ENOSPC is a full disk; anything else gets its errno as a code.
  static TtsException _fileFailure(FileSystemException e) {
    final int? errno = e.osError?.errorCode;
    return errno == 28
        ? const TtsException(TtsFailure.storage)
        : TtsException(TtsFailure.other, 'F${errno ?? ''}');
  }

  /// Where each sentence sits in [text], for highlighting; null where a
  /// splitter changed the sentence so it can't be found verbatim.
  static List<TextRange?> _locate(String text, List<String> sentences) {
    final List<TextRange?> out = [];
    int from = 0;
    for (final String sentence in sentences) {
      final String needle = sentence.trim();
      final int at = needle.isEmpty ? -1 : text.indexOf(needle, from);
      if (at < 0) {
        out.add(null);
      } else {
        out.add(TextRange(start: at, end: at + needle.length));
        from = at + needle.length;
      }
    }
    return out;
  }

  void stopSynthesis() {
    _generation++;
    systemTts.stop();
    nativeTts?.audioPlayer.stopAudio();
  }
}
