import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:neurokone/ui/voice_avatar.dart';
import 'package:neurokone/ui/voice_sheet.dart';
import 'package:neurokone/variables.dart' as vars;

/// The Android engine's voice screen (proposal D1), which the gear next to
/// Neurokõne in the system's text-to-speech settings opens. It runs on its own
/// entry point (engineSettings() in main.dart) inside KonesunteesSeaded.java.
class EngineSettingsApp extends StatelessWidget {
  const EngineSettingsApp({super.key});

  @override
  Widget build(BuildContext context) {
    // It sits among the system's settings, so it speaks the device's language.
    final Map<String, String> text =
        vars.langs[PlatformDispatcher.instance.locale.languageCode == 'et'
            ? 'Eesti'
            : 'English']!;
    return MaterialApp(
      supportedLocales: vars.locales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      title: text['engineTitle']!,
      theme: nkTheme(Brightness.light),
      darkTheme: nkTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: EnginePage(text: text),
    );
  }
}

/// The ten voices with a sample each. A tap makes the voice the engine's
/// default at once; "Valmis" and the back gesture only leave.
class EnginePage extends StatefulWidget {
  final Map<String, String> text;

  const EnginePage({super.key, required this.text});

  @override
  State<EnginePage> createState() => _EnginePageState();
}

class _EnginePageState extends State<EnginePage> {
  static const MethodChannel _channel = MethodChannel(
    'ee.ut.cs.nlp.neurokone/engine',
  );

  // Samples go through the engine itself, so they sound as other apps hear
  // them, at the speed set in the system's settings.
  final FlutterTts _tts = FlutterTts();
  late final Future<void> _ttsReady = _prepareTts();
  final ValueNotifier<Voice?> _previewing = ValueNotifier<Voice?>(null);
  int _run = 0;

  // The engine's default voice; null until read.
  Voice? _voice;

  Map<String, String> get text => widget.text;

  @override
  void initState() {
    super.initState();
    _loadVoice();
  }

  @override
  void dispose() {
    _tts.stop();
    _previewing.dispose();
    super.dispose();
  }

  Future<void> _loadVoice() async {
    final String? name = await _channel.invokeMethod<String>('voice');
    if (!mounted) return;
    setState(() {
      _voice = vars.voices.firstWhere(
        (v) => v.name == name,
        orElse: () => vars.voices.first,
      );
    });
  }

  Future<void> _prepareTts() async {
    _tts.setErrorHandler((_) => _previewing.value = null);
    await _tts.setEngine(vars.bundleID);
    await _tts.awaitSpeakCompletion(true);
  }

  Future<void> _choose(Voice voice) async {
    if (voice == _voice) return;
    setState(() => _voice = voice);
    await _channel.invokeMethod<void>('setVoice', {'voice': voice.name});
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text['engineSaved']!.replaceAll('{voice}', voice.name)),
          showCloseIcon: true,
        ),
      );
  }

  // Plays [voice]'s sample; a second tap stops it.
  Future<void> _preview(Voice voice) async {
    final bool same = _previewing.value == voice;
    final int run = ++_run;
    _previewing.value = same ? null : voice;
    await _tts.stop();
    if (same) return;
    try {
      await _ttsReady;
      if (run != _run) return;
      await _tts.setVoice({
        'name': vars.engineVoiceName(voice),
        'locale': 'et-EE',
      });
      if (run != _run) return;
      await _tts.speak(vars.voiceSample(voice.name));
    } finally {
      if (run == _run) _previewing.value = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Voice? voice = _voice;
    if (voice == null) return const SizedBox.shrink();
    final List<Voice> voices = [...vars.voices]
      ..sort((a, b) => a.name.compareTo(b.name));
    return AnimatedTheme(
      data: nkVoiceTheme(Theme.of(context), voice.color),
      child: Builder(
        builder: (context) {
          final NkTokens t = NkTokens.of(context);
          return Scaffold(
            appBar: AppBar(
              leading: const BackButton(onPressed: SystemNavigator.pop),
              title: Text(text['engineTitle']!),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    text['engineIntro']!,
                    style: TextStyle(fontSize: 14, color: t.muted),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (int i, Voice v) in voices.indexed) ...[
                        if (i > 0) Divider(height: 1, color: t.line),
                        _row(context, v, chosen: v == voice),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: SystemNavigator.pop,
                  child: Text(text['done']!),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // A voice row as in the app: avatar, name, a check on the chosen one
  // (tinted with its own colour) and its sample.
  Widget _row(BuildContext context, Voice v, {required bool chosen}) {
    final NkTokens t = NkTokens.of(context);
    return Semantics(
      selected: chosen,
      child: Material(
        color:
            chosen
                ? Color.alphaBlend(v.color.withValues(alpha: 0.16), t.card)
                : t.card,
        child: InkWell(
          onTap: () => _choose(v),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(
              children: [
                VoiceAvatar(v, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    v.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (chosen) Icon(Icons.check_rounded, color: t.accent),
                const SizedBox(width: 6),
                VoicePreviewButton(
                  voice: v,
                  previewing: _previewing,
                  onPressed: () => _preview(v),
                  text: text,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
