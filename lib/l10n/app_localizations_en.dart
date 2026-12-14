// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get languageEstonian => 'Estonian';

  @override
  String get languageEnglish => 'English';

  @override
  String get guide => 'Guide';

  @override
  String get about => 'About';

  @override
  String get theme => 'Theme';

  @override
  String get themeSystem => 'Same as device';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get ttsSettings => 'Text-to-speech settings';

  @override
  String get linkFailed => 'Couldn\'t open the link.';

  @override
  String get voice => 'Voice';

  @override
  String get system => 'System voice';

  @override
  String systemEngine(String engine) {
    return 'Speech engine: $engine';
  }

  @override
  String get systemDevice => 'The device\'s default voice';

  @override
  String get chooseVoice => 'Choose a voice';

  @override
  String get close => 'Close';

  @override
  String get preview => 'Play a sample';

  @override
  String get stopPreview => 'Stop the sample';

  @override
  String get previewHint => 'The play button plays a short sample.';

  @override
  String get tempo => 'Speed';

  @override
  String get resetTempo => 'Reset speed';

  @override
  String get systemTempo =>
      'Change the system voice\'s speed in the phone\'s settings.';

  @override
  String get open => 'Open';

  @override
  String get hint => 'Write here…';

  @override
  String get paste => 'Paste';

  @override
  String get copyText => 'Copy text';

  @override
  String get clearText => 'Clear text';

  @override
  String get copied => 'Text copied';

  @override
  String characters(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n characters',
      one: '1 character',
    );
    return '$_temp0';
  }

  @override
  String get speak => 'Speak';

  @override
  String get stop => 'Stop';

  @override
  String get synthesizing => 'Synthesizing…';

  @override
  String get retry => 'Try again';

  @override
  String get openSettings => 'Open settings';

  @override
  String get errNothing => 'There is nothing to read in the text.';

  @override
  String get errModel => 'The voice failed to load. Reinstall the app.';

  @override
  String get errMemory => 'Not enough memory. Close an app and try again.';

  @override
  String get errAudio => 'Sound can\'t be played right now.';

  @override
  String get errStorage => 'The device storage is full.';

  @override
  String get errNoEstonian => 'The speech engine has no Estonian voice.';

  @override
  String get errDataMissing => 'The Estonian voice data isn\'t downloaded.';

  @override
  String get errNetwork => 'The speech engine needs the internet.';

  @override
  String get errNotResponding => 'The speech engine isn\'t responding.';

  @override
  String errOther(String code) {
    return 'Synthesis failed (code $code).';
  }

  @override
  String statusOurs(String voice) {
    return 'The device uses Neurokõne ($voice) speech';
  }

  @override
  String statusOther(String engine) {
    return 'The device uses “$engine” speech';
  }

  @override
  String get statusApple => 'Neurokõne voices are in the system too';

  @override
  String get setUp => 'Set up';

  @override
  String get hide => 'Hide';

  @override
  String get engineTitle => 'Neurokõne voice';

  @override
  String get engineIntro =>
      'TalkBack and apps that don\'t choose a voice themselves use this voice.';

  @override
  String engineSaved(String voice) {
    return '$voice set as the default voice';
  }

  @override
  String get done => 'Done';

  @override
  String guideProgress(int done, int total) {
    return '$done of $total done';
  }

  @override
  String get showPicture => 'Show picture';

  @override
  String get hidePicture => 'Hide picture';

  @override
  String get stepDone => 'done';

  @override
  String get guideOpenTitle => 'Open the phone\'s text-to-speech settings';

  @override
  String get guideOpenText =>
      'Settings → System → Languages → Text-to-speech output';

  @override
  String get guideEngineTitle =>
      'Choose TartuNLP Neurokõne as the preferred engine';

  @override
  String get guideEngineText =>
      'Tap “Preferred engine” and choose TartuNLP Neurokõne.';

  @override
  String get guideEngineDone => 'The app noticed the choice.';

  @override
  String get guideVoiceTitle => 'Choose the default voice';

  @override
  String get guideVoiceText => 'TalkBack and other apps use this voice.';

  @override
  String get listen => 'Listen';

  @override
  String get guideTryTitle => 'Try it out';

  @override
  String get guideTryText =>
      'Turn on TalkBack or Select to Speak and listen to your phone.';

  @override
  String get openAccessibility => 'Open accessibility';

  @override
  String get guideAppleVoicesTitle => 'The Neurokõne voices are in the system';

  @override
  String get guideAppleVoicesText => 'The app adds them when it opens.';

  @override
  String get guideIosChooseTitle => 'Choose an Estonian voice';

  @override
  String get guideIosChooseText =>
      'Settings → Accessibility → Spoken Content → Voices → Estonian';

  @override
  String get guideMacChooseTitle =>
      'Choose a Neurokõne voice as the system voice';

  @override
  String get guideMacChooseText =>
      'System Settings → Accessibility → Spoken Content → System voice';

  @override
  String get guideAppleUseTitle => 'Use it in apps';

  @override
  String get guideAppleUseText =>
      'A Neurokõne voice reads in apps that let you choose Estonian or a voice, such as this one with the System voice.';

  @override
  String get guideIosNote =>
      'Speak Selection and Speak Screen take Estonian text for Finnish, so they don\'t read it with a Neurokõne voice. Turning off Detect Languages in Spoken Content doesn\'t help: they then read with a US English voice or the voice of the system language, and iOS doesn\'t offer Estonian as a system language.';

  @override
  String get guideMacNote =>
      'Speak Selection takes Estonian text for Finnish, so it doesn\'t read it with a Neurokõne voice. Turning off Detect languages in Spoken Content doesn\'t help: it then reads with a US English voice or the voice of the system language, and macOS doesn\'t offer Estonian as a system language.';

  @override
  String version(String version) {
    return 'Version $version';
  }

  @override
  String get website => 'TartuNLP website';

  @override
  String get privacyPolicy => 'Privacy policy';

  @override
  String get licences => 'Open-source licences';

  @override
  String get licencesText => 'Flutter, LiteRT, Vabamorf and more';

  @override
  String get feedback => 'Send feedback';

  @override
  String get feedbackText => 'On GitHub';

  @override
  String get welcomeTitle => 'Ten Estonian voices';

  @override
  String get welcomeText =>
      'Neurokõne reads text aloud right on the phone. Your data never leaves the device and no internet is needed.';

  @override
  String get welcomeSystemTitle => 'Use Neurokõne outside the app too';

  @override
  String get welcomeSystemText =>
      'When Neurokõne is the phone\'s speech engine, TalkBack, Select to Speak and other apps read text in the voice you choose.';

  @override
  String get welcomeAppleText =>
      'The Neurokõne voices are in the device\'s system too, so apps that let you choose Estonian or a voice can read with them.';

  @override
  String get next => 'Next';

  @override
  String get skip => 'Skip';

  @override
  String get setUpSystemVoice => 'Set up the system voice';

  @override
  String get later => 'Later';

  @override
  String get openGuide => 'Open the guide';

  @override
  String get shareAudio => 'Share the audio';

  @override
  String get termsTitle => 'Terms of use';

  @override
  String get termsIntro =>
      'Use of this model is prohibited for the following purposes:';

  @override
  String get termsCommercial =>
      'commercial purposes, including but not limited to the following activities when carried out for commercial gain: advertising, voicing audiobooks and e-books; films, videos and multimedia; creating and producing audio content, including marketing and training materials; podcasts. Commercial use is permitted only with prior written consent.';

  @override
  String get termsImmoral => 'immoral or unethical purposes;';

  @override
  String get termsPolitical => 'political purposes, including military use.';

  @override
  String termsContact(String email) {
    return 'For more information or to request permission for commercial use, please contact $email.';
  }

  @override
  String get termsCheckbox => 'I have read the terms of use and agree to them';

  @override
  String get agree => 'Agree';

  @override
  String get cancel => 'Cancel';
}
