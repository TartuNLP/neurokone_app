import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/synth/system_channel.dart';
import 'package:neurokone/ui/about_page.dart';
import 'package:neurokone/ui/engine_page.dart';
import 'package:neurokone/ui/guide_page.dart';
import 'package:neurokone/ui/main_page.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/theme_choice.dart';
import 'package:neurokone/ui/welcome_page.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_licences);

  if (Platform.isMacOS || Platform.isWindows) {
    await windowManager.ensureInitialized();
    // Wide enough for the two-column layout (proposal B6).
    WindowOptions windowOptions = const WindowOptions(
      minimumSize: Size(450, 575),
      size: Size(900, 640),
      center: true,
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // Read before the first frame, so a remembered language or theme doesn't
  // flash.
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  runApp(
    TtsApp(
      language: prefs.getString(TtsApp.languageKey),
      themeMode: themeModeFromPref(prefs.getString(themeKey)),
    ),
  );
}

/// Licences Flutter's licence page doesn't find by itself: the bundled font
/// and the native code (native/NOTICE).
Stream<LicenseEntry> _licences() async* {
  Future<String> load(String asset) => rootBundle.loadString(asset);
  yield LicenseEntryWithLineBreaks(const [
    'Roboto',
  ], await load('assets/licenses/Roboto_LICENSE.txt'));
  yield LicenseEntryWithLineBreaks(const [
    'nknorm',
    'Vabamorf',
    'PCRE2',
    'EstNLTK',
    'NLTK',
    'tts_preprocess_et',
  ], await load('native/NOTICE'));
  yield LicenseEntryWithLineBreaks(const [
    'EstNLTK',
    'NLTK',
    'LiteRT',
  ], await load('native/licenses/estnltk-APACHE-2.0.txt'));
  yield LicenseEntryWithLineBreaks(const [
    'tts_preprocess_et',
  ], await load('native/licenses/tts_preprocess_et-MIT.txt'));
  yield LicenseEntryWithLineBreaks(const [
    'PCRE2',
  ], await load('native/pcre2/LICENCE'));
}

/// The Android engine's voice screen (KonesunteesSeaded.java). Its own entry
/// point, so it starts without the app's models and text pipeline.
@pragma('vm:entry-point')
void engineSettings() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EngineSettingsApp());
}

class TtsApp extends StatefulWidget {
  /// The language chosen with the ET/EN buttons: 'et' or 'en'.
  static const String languageKey = 'language';

  /// The remembered choice; null follows the device's language.
  final String? language;

  /// The theme chosen in the menu; system follows the device.
  final ThemeMode themeMode;

  const TtsApp({super.key, this.language, this.themeMode = ThemeMode.system});

  @override
  State<TtsApp> createState() => _TtsAppState();
}

class _TtsAppState extends State<TtsApp> {
  late Locale? _locale =
      widget.language == null ? null : Locale(widget.language!);
  late final ThemeChoice _theme = ThemeChoice(widget.themeMode);
  final SystemChannel channel = SystemChannel();

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _theme,
      builder: (context, themeMode, _) => _app(themeMode),
    );
  }

  Widget _app(ThemeMode themeMode) {
    return MaterialApp(
      locale: _locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeListResolutionCallback: (device, _) => vars.appLocale(device),
      debugShowCheckedModeBanner: false,
      title: vars.appTitle,
      theme: nkTheme(Brightness.light),
      darkTheme: nkTheme(Brightness.dark),
      themeMode: themeMode,
      initialRoute: 'home',
      routes: {
        'home':
            (context) => MainPage(
              switchLanguage: _switchLanguage,
              theme: _theme,
              channel: channel,
            ),
        'guide': (context) => const GuidePage(),
        'about': (context) => const AboutPage(),
        'welcome': (context) => const WelcomePage(),
      },
    );
  }

  // Remembered, so the app opens in it next time (proposal A4).
  Future<void> _switchLanguage(String code) async {
    setState(() => _locale = Locale(code));
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(TtsApp.languageKey, code);
  }
}
