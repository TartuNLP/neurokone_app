import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_et.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('et'),
  ];

  /// Label of the ET language button.
  ///
  /// In en, this message translates to:
  /// **'Estonian'**
  String get languageEstonian;

  /// Label of the EN language button.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// The setup guide page and its menu item.
  ///
  /// In en, this message translates to:
  /// **'Guide'**
  String get guide;

  /// The About page and its menu item.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// Menu item and title of the dialog that chooses light, dark or the device's mode.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// Theme option: follow the device's light or dark mode.
  ///
  /// In en, this message translates to:
  /// **'Same as device'**
  String get themeSystem;

  /// Theme option: always light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// Theme option: always dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// Menu item that opens Android's text-to-speech settings.
  ///
  /// In en, this message translates to:
  /// **'Text-to-speech settings'**
  String get ttsSettings;

  /// Snackbar when a web or e-mail link fails to open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the link.'**
  String get linkFailed;

  /// Label of the voice card.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get voice;

  /// The phone's own speech engine, as a voice choice.
  ///
  /// In en, this message translates to:
  /// **'System voice'**
  String get system;

  /// Subtitle of the System voice on Android.
  ///
  /// In en, this message translates to:
  /// **'Speech engine: {engine}'**
  String systemEngine(String engine);

  /// Subtitle of the System voice on iOS and macOS.
  ///
  /// In en, this message translates to:
  /// **'The device\'s default voice'**
  String get systemDevice;

  /// Title of the voice sheet.
  ///
  /// In en, this message translates to:
  /// **'Choose a voice'**
  String get chooseVoice;

  /// Tooltip of the button that closes a sheet.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// Tooltip of a voice's play button.
  ///
  /// In en, this message translates to:
  /// **'Play a sample'**
  String get preview;

  /// Tooltip of a voice's play button while it plays.
  ///
  /// In en, this message translates to:
  /// **'Stop the sample'**
  String get stopPreview;

  /// Hint under the voice sheet.
  ///
  /// In en, this message translates to:
  /// **'The play button plays a short sample.'**
  String get previewHint;

  /// Label of the speaking-rate control.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get tempo;

  /// Tooltip of the speed chip, which resets it.
  ///
  /// In en, this message translates to:
  /// **'Reset speed'**
  String get resetTempo;

  /// Shown instead of the speed control for the System voice.
  ///
  /// In en, this message translates to:
  /// **'Change the system voice\'s speed in the phone\'s settings.'**
  String get systemTempo;

  /// Button that opens the phone's settings.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// Placeholder of the text field.
  ///
  /// In en, this message translates to:
  /// **'Write here…'**
  String get hint;

  /// Toolbar button.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get paste;

  /// Toolbar button.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get copyText;

  /// Toolbar button.
  ///
  /// In en, this message translates to:
  /// **'Clear text'**
  String get clearText;

  /// Snackbar after copying.
  ///
  /// In en, this message translates to:
  /// **'Text copied'**
  String get copied;

  /// Character counter under the text.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 character} other{{n} characters}}'**
  String characters(int n);

  /// The main button.
  ///
  /// In en, this message translates to:
  /// **'Speak'**
  String get speak;

  /// The main button while speaking.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// The main button while the first sentence is prepared.
  ///
  /// In en, this message translates to:
  /// **'Synthesizing…'**
  String get synthesizing;

  /// Snackbar action.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// Snackbar action and guide button.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get openSettings;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to read in the text.'**
  String get errNothing;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The voice failed to load. Reinstall the app.'**
  String get errModel;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Not enough memory. Close an app and try again.'**
  String get errMemory;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Sound can\'t be played right now.'**
  String get errAudio;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The device storage is full.'**
  String get errStorage;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The speech engine has no Estonian voice.'**
  String get errNoEstonian;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The Estonian voice data isn\'t downloaded.'**
  String get errDataMissing;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The speech engine needs the internet.'**
  String get errNetwork;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The speech engine isn\'t responding.'**
  String get errNotResponding;

  /// Error with an internal code.
  ///
  /// In en, this message translates to:
  /// **'Synthesis failed (code {code}).'**
  String errOther(String code);

  /// Status line: Neurokõne is the default engine.
  ///
  /// In en, this message translates to:
  /// **'The device uses Neurokõne ({voice}) speech'**
  String statusOurs(String voice);

  /// Status line: another engine is the default.
  ///
  /// In en, this message translates to:
  /// **'The device uses “{engine}” speech'**
  String statusOther(String engine);

  /// Status line on iOS and macOS.
  ///
  /// In en, this message translates to:
  /// **'Neurokõne voices are in the system too'**
  String get statusApple;

  /// Status line action that opens the guide.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get setUp;

  /// Tooltip of the status line's close button.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get hide;

  /// Title of the engine's voice screen.
  ///
  /// In en, this message translates to:
  /// **'Neurokõne voice'**
  String get engineTitle;

  /// Intro of the engine's voice screen.
  ///
  /// In en, this message translates to:
  /// **'TalkBack and apps that don\'t choose a voice themselves use this voice.'**
  String get engineIntro;

  /// Snackbar after choosing the engine's voice.
  ///
  /// In en, this message translates to:
  /// **'{voice} set as the default voice'**
  String engineSaved(String voice);

  /// Button that leaves a page.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// Progress of the setup steps.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} done'**
  String guideProgress(int done, int total);

  /// Link that shows a screenshot of a step.
  ///
  /// In en, this message translates to:
  /// **'Show picture'**
  String get showPicture;

  /// Link that hides the screenshot again.
  ///
  /// In en, this message translates to:
  /// **'Hide picture'**
  String get hidePicture;

  /// Screen-reader suffix of a finished step.
  ///
  /// In en, this message translates to:
  /// **'done'**
  String get stepDone;

  /// Android step 1.
  ///
  /// In en, this message translates to:
  /// **'Open the phone\'s text-to-speech settings'**
  String get guideOpenTitle;

  /// Android step 1: the path in Settings.
  ///
  /// In en, this message translates to:
  /// **'Settings → System → Languages → Text-to-speech output'**
  String get guideOpenText;

  /// Android step 2.
  ///
  /// In en, this message translates to:
  /// **'Choose TartuNLP Neurokõne as the preferred engine'**
  String get guideEngineTitle;

  /// Android step 2, not done yet.
  ///
  /// In en, this message translates to:
  /// **'Tap “Preferred engine” and choose TartuNLP Neurokõne.'**
  String get guideEngineText;

  /// Android step 2, done.
  ///
  /// In en, this message translates to:
  /// **'The app noticed the choice.'**
  String get guideEngineDone;

  /// Android step 3.
  ///
  /// In en, this message translates to:
  /// **'Choose the default voice'**
  String get guideVoiceTitle;

  /// Android step 3.
  ///
  /// In en, this message translates to:
  /// **'TalkBack and other apps use this voice.'**
  String get guideVoiceText;

  /// Button that plays the chosen voice through the engine.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get listen;

  /// Android step 4.
  ///
  /// In en, this message translates to:
  /// **'Try it out'**
  String get guideTryTitle;

  /// Android step 4.
  ///
  /// In en, this message translates to:
  /// **'Turn on TalkBack or Select to Speak and listen to your phone.'**
  String get guideTryText;

  /// Button that opens the accessibility settings.
  ///
  /// In en, this message translates to:
  /// **'Open accessibility'**
  String get openAccessibility;

  /// iOS/macOS step 1.
  ///
  /// In en, this message translates to:
  /// **'The Neurokõne voices are in the system'**
  String get guideAppleVoicesTitle;

  /// iOS/macOS step 1.
  ///
  /// In en, this message translates to:
  /// **'The app adds them when it opens.'**
  String get guideAppleVoicesText;

  /// iOS step 2.
  ///
  /// In en, this message translates to:
  /// **'Choose an Estonian voice'**
  String get guideIosChooseTitle;

  /// iOS step 2: the path in Settings (iOS has no Estonian UI, so it stays English).
  ///
  /// In en, this message translates to:
  /// **'Settings → Accessibility → Spoken Content → Voices → Estonian'**
  String get guideIosChooseText;

  /// macOS step 2.
  ///
  /// In en, this message translates to:
  /// **'Choose a Neurokõne voice as the system voice'**
  String get guideMacChooseTitle;

  /// macOS step 2: the path in System Settings.
  ///
  /// In en, this message translates to:
  /// **'System Settings → Accessibility → Spoken Content → System voice'**
  String get guideMacChooseText;

  /// iOS/macOS step 3.
  ///
  /// In en, this message translates to:
  /// **'Use it in apps'**
  String get guideAppleUseTitle;

  /// iOS/macOS step 3.
  ///
  /// In en, this message translates to:
  /// **'A Neurokõne voice reads in apps that let you choose Estonian or a voice, such as this one with the System voice.'**
  String get guideAppleUseText;

  /// iOS note under the steps. The setting names stay English (iOS has no Estonian UI).
  ///
  /// In en, this message translates to:
  /// **'Speak Selection and Speak Screen take Estonian text for Finnish, so they don\'t read it with a Neurokõne voice. Turning off Detect Languages in Spoken Content doesn\'t help: they then read with a US English voice or the voice of the system language, and iOS doesn\'t offer Estonian as a system language.'**
  String get guideIosNote;

  /// macOS note under the steps. The setting names stay English (macOS has no Estonian UI).
  ///
  /// In en, this message translates to:
  /// **'Speak Selection takes Estonian text for Finnish, so it doesn\'t read it with a Neurokõne voice. Turning off Detect languages in Spoken Content doesn\'t help: it then reads with a US English voice or the voice of the system language, and macOS doesn\'t offer Estonian as a system language.'**
  String get guideMacNote;

  /// App version on the About page.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String version(String version);

  /// About row.
  ///
  /// In en, this message translates to:
  /// **'TartuNLP website'**
  String get website;

  /// About row.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get privacyPolicy;

  /// About row.
  ///
  /// In en, this message translates to:
  /// **'Open-source licences'**
  String get licences;

  /// About row subtitle.
  ///
  /// In en, this message translates to:
  /// **'Flutter, LiteRT, Vabamorf and more'**
  String get licencesText;

  /// About row.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get feedback;

  /// About row subtitle: where feedback goes.
  ///
  /// In en, this message translates to:
  /// **'On GitHub'**
  String get feedbackText;

  /// Welcome page 1 title.
  ///
  /// In en, this message translates to:
  /// **'Ten Estonian voices'**
  String get welcomeTitle;

  /// Welcome page 1 text.
  ///
  /// In en, this message translates to:
  /// **'Neurokõne reads text aloud right on the phone. Your data never leaves the device and no internet is needed.'**
  String get welcomeText;

  /// Welcome page 2 title.
  ///
  /// In en, this message translates to:
  /// **'Use Neurokõne outside the app too'**
  String get welcomeSystemTitle;

  /// Welcome page 2 text on Android.
  ///
  /// In en, this message translates to:
  /// **'When Neurokõne is the phone\'s speech engine, TalkBack, Select to Speak and other apps read text in the voice you choose.'**
  String get welcomeSystemText;

  /// Welcome page 2 text on iOS and macOS.
  ///
  /// In en, this message translates to:
  /// **'The Neurokõne voices are in the device\'s system too, so apps that let you choose Estonian or a voice can read with them.'**
  String get welcomeAppleText;

  /// Welcome button to the next page or onwards.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// Welcome button that closes it.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// Welcome button that opens the guide.
  ///
  /// In en, this message translates to:
  /// **'Set up the system voice'**
  String get setUpSystemVoice;

  /// Welcome button that closes it without setting up.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// Welcome button on iOS and macOS.
  ///
  /// In en, this message translates to:
  /// **'Open the guide'**
  String get openGuide;

  /// Tooltip of the button that saves the speech as a WAV file and shares it.
  ///
  /// In en, this message translates to:
  /// **'Share the audio'**
  String get shareAudio;

  /// Title of the terms the user accepts before the first shared voice clip.
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get termsTitle;

  /// Lead-in to the list of prohibited uses in the terms dialog.
  ///
  /// In en, this message translates to:
  /// **'Use of this model is prohibited for the following purposes:'**
  String get termsIntro;

  /// First prohibited use in the terms dialog. Legal text: keep it word for word.
  ///
  /// In en, this message translates to:
  /// **'commercial purposes, including but not limited to the following activities when carried out for commercial gain: advertising, voicing audiobooks and e-books; films, videos and multimedia; creating and producing audio content, including marketing and training materials; podcasts. Commercial use is permitted only with prior written consent.'**
  String get termsCommercial;

  /// Second prohibited use in the terms dialog.
  ///
  /// In en, this message translates to:
  /// **'immoral or unethical purposes;'**
  String get termsImmoral;

  /// Third prohibited use in the terms dialog.
  ///
  /// In en, this message translates to:
  /// **'political purposes, including military use.'**
  String get termsPolitical;

  /// Last line of the terms dialog; the e-mail address is a link.
  ///
  /// In en, this message translates to:
  /// **'For more information or to request permission for commercial use, please contact {email}.'**
  String termsContact(String email);

  /// Checkbox in the terms dialog; Agree is enabled once it is ticked.
  ///
  /// In en, this message translates to:
  /// **'I have read the terms of use and agree to them'**
  String get termsCheckbox;

  /// Button that accepts the terms of use.
  ///
  /// In en, this message translates to:
  /// **'Agree'**
  String get agree;

  /// Button that closes the terms dialog without accepting the terms.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'et'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'et':
      return AppLocalizationsEt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
