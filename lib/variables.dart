import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:flutter/material.dart';

const String bundleID = 'ee.ut.cs.nlp.neurokone';

const String appTitle = 'TartuNLP Neurokõne';
// Must be kept in step with pubspec.yaml's `version:` (shown in the instructions
// page footer); deriving it at runtime would remove the duplication.
const String appVersion = 'v1.9.3';

String initialLanguage = 'Eesti';

List<Locale> locales = const [Locale('en', 'US'), Locale('et', 'ET')];

//Defaults for Estonian and English UI.
const Map<String, Map<String, String>> langs = {
  'Eesti': {
    'loading': 'Mudelite laadimine...',
    'engine': 'Sünteeshääl:',
    'TTS settings': 'Kõnesünteesi seaded',
    'back': 'Tagasi',
    'instructions': 'Juhised',
    'privacy policy': 'Privaatsuspoliitika',
    'introductionText':
        'Vali sünteeshääl, kirjuta tekst alla lahtrisse ning saad kuulata sünteesitud kõne.',
    'instructionText':
        'Valikus on süsteemi hääl ning meie 10 sünteeshäält. Süsteemi hääle puhul esitatakse teksti telefoni eelistatud kõnesünteesi mootori abil, selle muutmiseks tuleb suunduda operatsioonisüsteemi kõnesünteesi seadetesse.',
    'instructionTextAndroid':
        'Süsteemi kõnesünteesi seadetesse saab liikuda läbi rakenduse vajutades häälevalikust paremal olevat seadete nuppu või päismenüüst valida "Kõnesünteesi seaded"',
    'instructionTextApple':
        'Süsteemi kõnesünteesi häält saab muuta liikudes seadetesse:\nSettings -> Accessibility -> Spoken content -> Voices -> Language (-> Language variant) (-> Engine)\nning valides soovitud kõneleja.',
    'enableEngineAppText':
        'Vaikimisi kõnesünteesimootori muutmine rakenduse kaudu',
    'enableEngineAppLabel':
        'Avage süsteemi kõnesünteesi seaded vajutades sünteeshääle valikust paremal olevat nuppu või avades päise menüü ja vajutades "Kõnesünteesi seaded". Veenduge, et valitud keel oleks Eesti. Avage valik "Eelistatud kõnesünteesi mootor" ning valige soovitud mootor. Avanenud hüpikaknas vajutage OK. Seejärel liikuge tagasi. Veelkord tagasi liikudes jõuate uuesti rakendusse.',
    'enableEngineApp': 'assets/tutorials/muuda_mootor_rakendusest.gif',
    'enableEngineSettingsText':
        'Vaikimisi kõnesünteesimootori muutmine seadetest',
    'enableEngineSettingsLabel':
        'Rakenduseväliselt kõnesünteesimootori muutmiseks liikuge Seadete rakendusse, avage valik Süsteem - Keeled ja sisend - Kõnesünteesi väljund. Veenduge, et valitud keel oleks Eesti. Avage valik "Eelistatud kõnesünteesi mootor" ning valige soovitud mootor. Avanenud hüpikaknas vajutage OK. Liikuge tagasi.',
    'enableEngineSettings': 'assets/tutorials/muuda_mootor.gif',
    'configureEngineText': 'Neurokõne süsteemi hääle vahetamine',
    'configureEngineLabel':
        'Liikuge kõnesünteesi seadetesse. Kui eelistatud kõnesünteesi mootoriks on valitud TartuNLP Neurokõne, siis avage sellest valikust paremal olevast nupust menüü. Valige soovitud hääl.',
    'configureEngine': 'assets/tutorials/muuda_haal.gif',
    'understood': 'Sain aru',
    'Eesti': 'Raadionupp, Rakenduse keel, Eesti',
    'English': 'Raadionupp, Rakenduse keel, Inglise',
    'more': 'Menüü nupp, Rohkem',
    'system': 'Süsteemi hääl',
    'slider': 'Kõne tempo',
    'normal': 'standard',
    'minimum': 'minimaalne',
    'maximum': 'maksimaalne',
    'reset': 'Lähtesta',
    'resetLabel': 'Lähtesta kõne tempo',
    'clearLabel': 'Kustuta tekst',
    'copyLabel': 'Kopeeri tekst',
    'copy': 'Tekst kopeeritud!',
    'speak': 'Räägi',
    'stop': 'Peata',
    'slow': 'Aeglane',
    'fast': 'Kiire',
    'dropdown': 'Vali hääl',
    'hint': 'Kirjuta siia...',
    'tempo': 'Tempo',
    'voice': 'Hääl',
    'chooseVoice': 'Vali hääl',
    'close': 'Sulge',
    'systemEngine': 'Telefoni mootor: {engine}',
    'systemDevice': 'Seadme vaikimisi hääl',
    'previewHint': 'Kuulamisnupp mängib lühikese näidise.',
    'preview': 'Kuula näidist',
    'stopPreview': 'Peata näidis',
    'engineTitle': 'Neurokõne hääl',
    'engineIntro':
        'Seda häält kasutavad TalkBack ja rakendused, mis ise häält ei vali.',
    'engineSaved': '{voice} seatud vaikimisi hääleks',
    'done': 'Valmis',
    'resetTempo': 'Lähtesta tempo',
    'systemTempo': 'Süsteemi hääle tempot muudad telefoni seadetes.',
    'open': 'Ava',
    'paste': 'Kleebi',
    'chars': '{n} tähemärki',
    'char': '1 tähemärk',
    'synthesizing': 'Sünteesin…',
    'retry': 'Proovi uuesti',
    'openSettings': 'Ava seaded',
    'errNothing': 'Tekstis pole midagi ette lugeda.',
    'errModel': 'Hääle laadimine ebaõnnestus. Paigalda rakendus uuesti.',
    'errMemory': 'Mälu jäi väheks. Sulge mõni rakendus ja proovi uuesti.',
    'errAudio': 'Heli ei saa praegu esitada.',
    'errStorage': 'Seadme salvestusruum on täis.',
    'errNoEstonian': 'Telefoni mootoril pole eesti häält.',
    'errDataMissing': 'Eesti hääle andmed on alla laadimata.',
    'errNetwork': 'Telefoni mootor vajab internetti.',
    'errNotResponding': 'Telefoni kõnesünteesi mootor ei vasta.',
    'errOther': 'Süntees ebaõnnestus (kood {code}).',
    'statusOurs': 'Seade kasutab Neurokõne ({voice}) sünteesi',
    'statusOther': 'Seade kasutab „{engine}“ sünteesi',
    'statusApple': 'Neurokõne hääled on ka süsteemis',
    'setUp': 'Seadista',
    'guide': 'Juhend',
    'hide': 'Peida',
  },
  'English': {
    'loading': 'Models loading...',
    'engine': 'Text-to-speech voice:',
    'TTS settings': 'Text-to-speech settings',
    'back': 'Back',
    'instructions': 'Instructions',
    'privacy policy': 'Privacy Policy',
    'introductionText':
        'Choose a synthesis engine, write something into the textfield below and you can listen to synthesized speech.',
    'instructionText':
        'There are System voice and 10 of our voices to select from. In case of the System voice, you will need to head to the system\'s text-to-speech settings in order to change the used engine and its options.',
    'instructionTextAndroid':
        'The system\'s text-to-speech settings can be opened through this app by tapping on the right gear icon next to the voice selection or by opening the menu on the upper-right corner and tapping "Text-to-speech settings".\nTo access text-to-speech settings externally, go to Settings -> System -> Languages & input -> (Advanced ->) subcategory Speech -> Text-to-speech output.',
    'instructionTextApple':
        'The system text-to-speech voice can be changed by going to:\nSettings -> Accessibility -> Spoken content -> Voices -> Language (-> Language variant) (-> Engine)\nand selecting the desired voice.',
    'enableEngineAppText':
        'Changing the system speech synthesis engine from the app',
    'enableEngineAppLabel':
        'Open Text-to-speech settings by tapping on the gear on the right side of the voice selection or by opening the header menu and tapping Text-to-speech settings. Make sure that the selected language is Estonian. Open the Preferred engine option and choose an engine, in our case TartuNLP Neurokone. Confirm by tapping OK in the pop-up window. Finally, go back. Going back once more takes you back to the app.',
    'enableEngineApp': 'assets/tutorials/enable_engine_from_app.gif',
    'enableEngineSettingsText':
        'Changing the system speech synthesis engine from settings',
    'enableEngineSettingsLabel':
        'To change the system\'s text-to-speech engine without using the app, open Settings. Navigate to System - Languages and input - Text-to-speech output. Make sure that the selected language is Estonian. Open the Preferred engine option and choose an engine, in out case TartuNLP Neurokone. Confirm by tapping OK in the pop-up window. Finally, go back.',
    'enableEngineSettings': 'assets/tutorials/enable_engine.gif',
    'configureEngineText': 'Changing the default speaker',
    'configureEngineLabel':
        'Go to Text-to-speech settings. If the chosen preferred engine is TartuNLP Neurokõne, tap the gear icon next to the option. Choose your preferred speaker.',
    'configureEngine': 'assets/tutorials/configure_engine.gif',
    'understood': 'I understand',
    'Eesti': 'Radiobutton, App language, Estonian',
    'English': 'Radiobutton, App language, English',
    'more': 'Menu button, More',
    'system': 'System voice',
    'slider': 'Speech tempo',
    'normal': 'standard',
    'minimum': 'minimum',
    'maximum': 'maximum',
    'reset': 'Reset',
    'resetLabel': 'Reset speech tempo',
    'clearLabel': 'Clear text',
    'copyLabel': 'Copy text',
    'copy': 'Text copied!',
    'speak': 'Speak',
    'stop': 'Stop',
    'slow': 'Slow',
    'fast': 'Fast',
    'dropdown': 'Choose voice',
    'hint': 'Write here...',
    'tempo': 'Speed',
    'voice': 'Voice',
    'chooseVoice': 'Choose a voice',
    'close': 'Close',
    'systemEngine': 'Phone engine: {engine}',
    'systemDevice': "The device's default voice",
    'previewHint': 'The play button plays a short sample.',
    'preview': 'Play a sample',
    'stopPreview': 'Stop the sample',
    'engineTitle': 'Neurokõne voice',
    'engineIntro':
        "TalkBack and apps that don't choose a voice themselves use this voice.",
    'engineSaved': '{voice} set as the default voice',
    'done': 'Done',
    'resetTempo': 'Reset speed',
    'systemTempo': "Change the system voice's speed in the phone's settings.",
    'open': 'Open',
    'paste': 'Paste',
    'chars': '{n} characters',
    'char': '1 character',
    'synthesizing': 'Synthesizing…',
    'retry': 'Try again',
    'openSettings': 'Open settings',
    'errNothing': 'There is nothing to read in the text.',
    'errModel': 'The voice failed to load. Reinstall the app.',
    'errMemory': 'Not enough memory. Close an app and try again.',
    'errAudio': "Sound can't be played right now.",
    'errStorage': 'The device storage is full.',
    'errNoEstonian': "The phone's engine has no Estonian voice.",
    'errDataMissing': "The Estonian voice data isn't downloaded.",
    'errNetwork': "The phone's engine needs the internet.",
    'errNotResponding': "The phone's speech engine isn't responding.",
    'errOther': 'Synthesis failed (code {code}).',
    'statusOurs': 'The device uses Neurokõne ({voice}) speech',
    'statusOther': 'The device uses “{engine}” speech',
    'statusApple': 'Neurokõne voices are in the system too',
    'setUp': 'Set up',
    'guide': 'Guide',
    'hide': 'Hide',
  },
};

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
String voiceSample(String name) => 'Tere, mina olen $name.';

/// A voice's name in the Android engine's voice list (Konesuntees.VOICE_NAMES).
String engineVoiceName(Voice voice) =>
    'et-ee-x-${voice.name.toLowerCase().replaceAll('ü', 'y')}-local';

const String slowTempoIconPath = 'assets/icons_logos/snail-clean.svg';
const String fastTempoIconPath = 'assets/icons_logos/horse-clean.svg';

const String synthModel = 'fastspeech2-est';
const String vocModel = 'hifigan-est.v2';
