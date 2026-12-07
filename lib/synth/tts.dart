import 'dart:io';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/synth/native_text.dart';
import 'package:neurokone/synth/native_tts.dart';
import 'package:neurokone/synth/processors.dart';
import 'package:path_provider/path_provider.dart';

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

  bool stop = false;
  String engine = '';

  Logger logger = Logger();

  Tts(this.isIOS) {
    if (Platform.isAndroid || Platform.isIOS) {
      nativeTts = NativeTts();
    }
    initSystemTts();
  }

  //Loads Android system's tts engine.
  void initSystemTts() async {
    if (Platform.isAndroid) {
      //copies models to the Android system-TTS service's storage
      _copyModel('${vars.synthModel}.tflite');
      _copyModel('${vars.vocModel}.tflite');
    }
    systemTts = FlutterTts();
    //Synchronizes the tts output so that an audio clip is not played until the previous one has finished.
    await systemTts.awaitSpeakCompletion(true);
  }

  void _copyModel(String model) async {
    final Directory docDir = await getApplicationSupportDirectory();
    final String localPath = docDir.path;
    File file = File('$localPath/$model');
    final asset = await rootBundle.load('assets/$model');
    // Size comparison so app updates that ship a different model replace the
    // stale copy (the old skip-if-exists kept outdated models forever).
    if (file.existsSync() && file.lengthSync() == asset.lengthInBytes) {
      logger.d('Model $model is up to date, no need to copy.');
    } else {
      logger.d('Copying model $model to ${file.path}');
      final buffer = asset.buffer;
      await file.writeAsBytes(
          buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes));
    }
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

  speak(String text, double speed, bool isSystem, int? voice) {
    stop = false;
    if (Platform.isMacOS) {
      // No in-app inference on macOS: named voices come from the registered
      // EestiTtsMacOS system extension.
      _systemSynthesis(text,
          voiceName: voice == null ? null : vars.voices[voice].getName(),
          speed: speed);
    } else {
      isSystem ? _systemSynthesis(text) : _nativeSynthesis(text, speed, voice!);
    }
  }

  _systemSynthesis(String text, {String? voiceName, double? speed}) async {
    if (Platform.isAndroid) {
      await systemTts.setEngine(engine);
      await systemTts.setLanguage('$lang-$locale');
    }
    if (voiceName != null) {
      await systemTts.setVoice({'name': voiceName, 'locale': '$lang-$locale'});
    }
    if (speed != null) {
      // App slider is 0.5-1.9 with 1.0 = normal; flutter_tts normal is 0.5.
      await systemTts.setSpeechRate(speed * 0.5);
    }
    await systemTts.speak(text);
  }

  _nativeSynthesis(String text, double speed, int voice) async {
    final native = nativeTts;
    if (native == null) return;
    final List<String>? sentences = await _nativeText.split(text);
    if (sentences != null) {
      // nknorm normalises whole sentences, as in training, and splits only
      // the long ones into clauses afterwards.
      for (String sentence in sentences) {
        if (stop) break;
        // NativeTts feeds 1 / speed as the duration multiplier.
        final List<String> inputs =
            await _nativeText.modelInputs(sentence, durationScale: 1 / speed) ??
            [await _preprocessor.preprocess(sentence)];
        for (String input in inputs) {
          if (stop) break;
          await native.nativeTextToSpeech(input, voice, speed);
        }
      }
    } else {
      for (String sentence in _sentProcessor.splitSentences(text)) {
        if (stop) break;
        String processedSentence = await _preprocessor.preprocess(sentence);
        if (stop) break;
        await native.nativeTextToSpeech(processedSentence, voice, speed);
      }
    }
    stop = false;
  }

  void stopSynthesis() {
    stop = true;
    systemTts.stop();
    nativeTts?.audioPlayer.stopAudio();
  }
}
