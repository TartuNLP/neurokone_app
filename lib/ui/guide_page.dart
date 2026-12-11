import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/engine_status.dart';
import 'package:neurokone/ui/platform_info.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:neurokone/ui/voice_avatar.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:shared_preferences/shared_preferences.dart';

enum _Step { open, engine, voice, tryIt }

/// Juhend (proposal C1): the steps that make Neurokõne the phone's voice.
/// On Android they tick themselves off as the app sees them done; iOS and
/// macOS only let the app see whether the voices are registered.
class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> with WidgetsBindingObserver {
  // Steps the app can't see afterwards, remembered once done.
  static const String _openedKey = 'guide_settings_opened';
  static const String _heardKey = 'guide_heard';
  static const String _triedKey = 'guide_tried';

  // Android.
  bool _opened = false;
  bool _engineIsOurs = false;
  bool _heard = false;
  bool _tried = false;
  Voice _engineVoice = vars.voices.first;
  bool _playing = false;

  // iOS and macOS.
  bool _voicesRegistered = false;

  // The step whose screenshot is open.
  _Step? _picture;

  // Android: plays the chosen voice through the engine, as TalkBack hears
  // it. iOS and macOS: lists the system's voices.
  final FlutterTts _tts = FlutterTts();
  Future<void>? _engineReady;

  Set<_Step> get _done => {
    if (_opened || _engineIsOurs) _Step.open,
    if (_engineIsOurs) _Step.engine,
    if (_heard) _Step.voice,
    if (_tried) _Step.tryIt,
  };

  _Step? get _current {
    final Set<_Step> done = _done;
    for (final _Step step in _Step.values) {
      if (!done.contains(step)) return step;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tts.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Settings: see what changed there.
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _opened = prefs.getBool(_openedKey) ?? false;
    _heard = prefs.getBool(_heardKey) ?? false;
    _tried = prefs.getBool(_triedKey) ?? false;
    await _check();
  }

  // What the app can see for itself.
  Future<void> _check() async {
    if (Platform.isAndroid) {
      final String? engine = await PlatformInfo.defaultEngine();
      final String? voice = await PlatformInfo.engineVoice();
      final bool reader = await PlatformInfo.screenReaderOn();
      if (reader && !_tried) _remember(_triedKey);
      if (!mounted) return;
      setState(() {
        _engineIsOurs = engine == vars.bundleID;
        _engineVoice = vars.voices.firstWhere(
          (v) => v.name == voice,
          orElse: () => vars.voices.first,
        );
        if (reader) _tried = true;
      });
    } else {
      final bool registered = await EngineStatus.appleVoicesRegistered(_tts);
      if (mounted) setState(() => _voicesRegistered = registered);
    }
  }

  Future<void> _remember(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }

  Future<void> _openTtsSettings() async {
    if (!_opened) {
      setState(() => _opened = true);
      _remember(_openedKey);
    }
    await PlatformInfo.openTtsSettings();
  }

  Future<void> _chooseVoice(Voice voice) async {
    setState(() => _engineVoice = voice);
    await PlatformInfo.setEngineVoice(voice.name);
  }

  // Plays the chosen voice's sample through the engine; a second tap stops.
  Future<void> _listen() async {
    if (_playing) {
      await _tts.stop();
      return;
    }
    setState(() => _playing = true);
    try {
      await (_engineReady ??= () async {
        await _tts.setEngine(vars.bundleID);
        await _tts.awaitSpeakCompletion(true);
      }());
      await _tts.setVoice({
        'name': vars.engineVoiceName(_engineVoice),
        'locale': 'et-EE',
      });
      await _tts.speak(vars.voiceSample(_engineVoice.name));
      if (!_heard) _remember(_heardKey);
      _heard = true;
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = NkTokens.of(context);
    final bool android = Platform.isAndroid;
    final List<Widget> steps =
        android ? _androidSteps(context) : _appleSteps(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.guide)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        children: [
          if (android) ...[_progress(context), const SizedBox(height: 12)],
          for (final Widget step in steps) ...[
            step,
            const SizedBox(height: 10),
          ],
          if (!android)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                Platform.isIOS ? l.guideIosNote : l.guideMacNote,
                style: TextStyle(fontSize: 13.5, height: 1.35, color: t.muted),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 52,
          child: FilledButton(
            onPressed:
                !android || _current == null
                    ? () => Navigator.pop(context)
                    : null,
            child: Text(l.done),
          ),
        ),
      ),
    );
  }

  Widget _progress(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = NkTokens.of(context);
    final int done = _done.length;
    final int total = _Step.values.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.guideProgress(done, total),
          style: TextStyle(fontSize: 13.5, color: t.muted),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(value: done / total, minHeight: 4),
          ),
        ),
      ],
    );
  }

  List<Widget> _androidSteps(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final Set<_Step> done = _done;
    final _Step? current = _current;
    final Widget openSettings = _action(
      l.openSettings,
      Icons.open_in_new_rounded,
      _openTtsSettings,
    );
    return [
      _step(
        context,
        number: 1,
        done: done.contains(_Step.open),
        current: current == _Step.open,
        title: l.guideOpenTitle,
        text: l.guideOpenText,
        extra: done.contains(_Step.open) ? null : openSettings,
        picture: _Step.open,
        asset: 'settings',
      ),
      _step(
        context,
        number: 2,
        done: done.contains(_Step.engine),
        current: current == _Step.engine,
        title: l.guideEngineTitle,
        text:
            done.contains(_Step.engine) ? l.guideEngineDone : l.guideEngineText,
        extra: current == _Step.engine ? openSettings : null,
        picture: _Step.engine,
        asset: 'engine',
      ),
      _step(
        context,
        number: 3,
        done: done.contains(_Step.voice),
        current: current == _Step.voice,
        title: l.guideVoiceTitle,
        text: l.guideVoiceText,
        extra: _voicePicker(context),
      ),
      _step(
        context,
        number: 4,
        done: done.contains(_Step.tryIt),
        current: current == _Step.tryIt,
        title: l.guideTryTitle,
        text: l.guideTryText,
        extra:
            done.contains(_Step.tryIt)
                ? null
                : _action(
                  l.openAccessibility,
                  Icons.open_in_new_rounded,
                  PlatformInfo.openAccessibilitySettings,
                ),
        picture: _Step.tryIt,
        asset: 'accessibility',
      ),
    ];
  }

  // iOS and macOS let the app see only the first step.
  List<Widget> _appleSteps(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final bool ios = Platform.isIOS;
    return [
      _step(
        context,
        number: 1,
        done: _voicesRegistered,
        current: !_voicesRegistered,
        title: l.guideAppleVoicesTitle,
        text: l.guideAppleVoicesText,
      ),
      _step(
        context,
        number: 2,
        done: false,
        current: _voicesRegistered,
        title: ios ? l.guideIosChooseTitle : l.guideMacChooseTitle,
        text: ios ? l.guideIosChooseText : l.guideMacChooseText,
      ),
      _step(
        context,
        number: 3,
        done: false,
        current: false,
        title: l.guideAppleUseTitle,
        text: l.guideAppleUseText,
      ),
    ];
  }

  Widget _step(
    BuildContext context, {
    required int number,
    required bool done,
    required bool current,
    required String title,
    required String text,
    Widget? extra,
    _Step? picture,
    String? asset,
  }) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = NkTokens.of(context);
    final Color numberBackground =
        done
            ? t.okBackground
            : current
            ? t.fill
            : t.line;
    final Color numberForeground =
        done
            ? t.okForeground
            : current
            ? t.onFill
            : t.muted;
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: current ? t.accent : Colors.transparent,
          width: 2,
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: numberBackground,
              shape: BoxShape.circle,
            ),
            child: Semantics(
              label: done ? '$number, ${l.stepDone}' : '$number',
              child: ExcludeSemantics(
                child:
                    done
                        ? Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: numberForeground,
                        )
                        : Text(
                          '$number',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: numberForeground,
                          ),
                        ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 3),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: done ? FontWeight.w400 : FontWeight.w500,
                    color: done ? t.muted : t.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: t.muted,
                  ),
                ),
                if (extra != null) ...[const SizedBox(height: 10), extra],
                if (picture != null && asset != null)
                  _pictureLink(context, picture, asset),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // "Näita pilti": a current screenshot of that step, in the app's language.
  Widget _pictureLink(BuildContext context, _Step step, String asset) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = NkTokens.of(context);
    final bool open = _picture == step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          onPressed: () => setState(() => _picture = open ? null : step),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(0, 40),
          ),
          child: Text(open ? l.hidePicture : l.showPicture),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topLeft,
          child:
              open
                  ? Container(
                    margin: const EdgeInsets.only(top: 2, bottom: 4),
                    decoration: BoxDecoration(
                      border: Border.all(color: t.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/guide/${asset}_${l.localeName}.webp',
                      width: 260,
                      excludeFromSemantics: true,
                    ),
                  )
                  : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  // Step 3: the ten avatars (tap to choose) and a play button.
  Widget _voicePicker(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final List<Voice> voices = [...vars.voices]
      ..sort((a, b) => a.name.compareTo(b.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final Voice v in voices)
              Semantics(
                button: true,
                selected: v == _engineVoice,
                inMutuallyExclusiveGroup: true,
                label: v.name,
                excludeSemantics: true,
                child: Tooltip(
                  message: v.name,
                  child: InkResponse(
                    onTap: () => _chooseVoice(v),
                    radius: 24,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color:
                              v == _engineVoice ? v.color : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: VoiceAvatar(v, size: 36),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _action(
              l.listen,
              _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              _listen,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                _engineVoice.name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _action(String label, IconData icon, VoidCallback onPressed) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
