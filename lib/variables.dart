import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:flutter/material.dart';

const String bundleID = 'ee.ut.cs.nlp.neurokone';

const String appTitle = 'TartuNLP Neurokõne';

/// The app's language for the device's preferred languages: the first of
/// them that it speaks, else English.
Locale appLocale(List<Locale>? preferred) {
  for (final Locale locale in preferred ?? const <Locale>[]) {
    if (locale.languageCode == 'et' || locale.languageCode == 'en') {
      return Locale(locale.languageCode);
    }
  }
  return const Locale('en');
}

//The ten speakers in model order: the index is the model's speaker_ids input,
//part of the model contract, so this order never changes. Colours and icons
//are the ones neurokone.ee uses for each voice.
const List<Voice> voices = [
  Voice('Mari', 0, NkColors.yellow, VoiceIcon.dots),
  Voice('Tambet', 1, NkColors.purple, VoiceIcon.rings),
  Voice('Liivika', 2, NkColors.purple, VoiceIcon.bars),
  Voice('Kalev', 3, NkColors.teal, VoiceIcon.waves),
  Voice('Külli', 4, NkColors.yellow, VoiceIcon.dots),
  Voice('Meelis', 5, NkColors.teal, VoiceIcon.bars),
  Voice('Albert', 6, NkColors.purple, VoiceIcon.waves),
  Voice('Indrek', 7, NkColors.red, VoiceIcon.rings),
  Voice('Vesta', 8, NkColors.red, VoiceIcon.waves),
  Voice('Peeter', 9, NkColors.red, VoiceIcon.dots),
];

/// The sample a voice reads when its play button is pressed, in the app and
/// on the engine's screen.
String voiceSample(String name) => 'Tere! Mina olen $name.';

/// A voice's name in ASCII: külli for Külli.
String voiceSlug(Voice voice) => voice.name.toLowerCase().replaceAll('ü', 'y');

/// A voice's name in the Android engine's voice list (Konesuntees.VOICE_NAMES).
String engineVoiceName(Voice voice) => 'et-ee-x-${voiceSlug(voice)}-local';

const String slowTempoIconPath = 'assets/icons_logos/snail-clean.svg';
const String fastTempoIconPath = 'assets/icons_logos/horse-clean.svg';

const String synthModel = 'fastspeech2-est';
const String vocModel = 'hifigan-est.v2';
