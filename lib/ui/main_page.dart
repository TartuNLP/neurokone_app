import 'dart:io' show Directory, Platform;
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/synth/tts_failure.dart';
import 'package:neurokone/ui/engine_status.dart';
import 'package:neurokone/ui/highlight_controller.dart';
import 'package:neurokone/ui/page_view.dart';
import 'package:neurokone/ui/platform_info.dart';
import 'package:neurokone/synth/system_channel.dart';
import 'package:neurokone/ui/header.dart';
import 'package:neurokone/ui/speed_control.dart';
import 'package:neurokone/ui/terms_dialog.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/theme_choice.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:neurokone/ui/voice_avatar.dart';
import 'package:neurokone/ui/voice_sheet.dart';
import 'package:neurokone/ui/welcome_page.dart';
import 'package:neurokone/synth/tts.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MainPage extends StatefulWidget {
  final ValueChanged<String> switchLanguage;
  final ThemeChoice theme;
  final SystemChannel channel;

  const MainPage({
    super.key,
    required this.switchLanguage,
    required this.theme,
    required this.channel,
  });

  @override
  State<MainPage> createState() => MainPageState();
}

/// What the main button shows (proposal B3).
enum PlayState { idle, preparing, speaking }

class MainPageState extends State<MainPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  Logger logger = Logger();

  //The key the is_first_run package kept, so people who have already seen the
  //instructions don't get them again after updating.
  static const String _firstRunKey = 'is_first_run';
  static const String _voiceKey = 'voice';
  static const String _statusDismissedKey = 'status_dismissed';

  Voice _voice = vars.voices[0];

  //Speed of the synthetic voice.
  double _speed = 1.0;

  final HighlightController _controller = HighlightController();
  final FocusNode _textFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  double _lastKeyboard = 0;
  bool _hasText = false;

  PlayState _state = PlayState.idle;
  // Glides through each clip over the time it plays.
  late final AnimationController _progressBar = AnimationController(
    vsync: this,
  );

  // Keeps the text field (and its focus) when the layout switches to the
  // scrolling one: on a short phone that happens as the keyboard opens, and
  // rebuilding the field there closed the keyboard again at once (iPhone SE).
  final GlobalKey _textCardKey = GlobalKey();

  // Moves on with every start and stop, so a finished or stopped run can't
  // reset the state of the one after it.
  int _run = 0;

  // The voice whose sample is playing in the voice sheet.
  final ValueNotifier<Voice?> _previewing = ValueNotifier<Voice?>(null);

  EngineStatus? _status;
  String? _dismissedStatus;

  // Android: the default engine's display name, for the System voice.
  String? _engineLabel;

  // The text being rendered into a WAV file to share (proposal B7).
  bool _sharing = false;
  final GlobalKey _shareKey = GlobalKey();

  late Tts tts;

  // The voice-coloured tokens of the last build, for the parts built from
  // this State's context, which sits above the voice theme.
  late NkTokens _tokens;

  AppLocalizations get l => AppLocalizations.of(context);

  bool get _systemSpeedOnly => _voice.isSystem && !Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      // Only the button depends on whether there is text; the toolbar and
      // counter listen to the controller themselves.
      final bool hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText) setState(() => _hasText = hasText);
    });
    _textFocus.addListener(() => setState(() {}));
    tts = Tts(Platform.isIOS);
    WidgetsBinding.instance.addObserver(this);
    _restore();
    _refreshEngine();
    _firstTimeInstructions();
  }

  Future<void> _restore() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? name = prefs.getString(_voiceKey);
    final String? dismissed = prefs.getString(_statusDismissedKey);
    if (!mounted) return;
    setState(() {
      _dismissedStatus = dismissed;
      if (name == Voice.system.name) {
        _voice = Voice.system;
      } else {
        for (final Voice v in vars.voices) {
          if (v.name == name) _voice = v;
        }
      }
    });
  }

  Future<void> _refreshEngine() async {
    await tts.loadSystemDefaultEngine();
    final EngineStatus? status = await EngineStatus.load(tts);
    final String? label =
        Platform.isAndroid && tts.engine.isNotEmpty
            ? await PlatformInfo.engineLabel(tts.engine) ?? tts.engine
            : null;
    if (mounted) {
      setState(() {
        _status = status;
        _engineLabel = label;
      });
    }
  }

  String get _systemSubtitle {
    final String? label = _engineLabel;
    return label == null ? l.systemDevice : l.systemEngine(label);
  }

  // The welcome (C2), the first time the app is opened.
  Future<void> _firstTimeInstructions() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_firstRunKey) ?? true) {
      await prefs.setBool(_firstRunKey, false);
      if (!mounted) return;
      final Object? result = await Navigator.pushNamed(context, 'welcome');
      if (mounted && result == WelcomeResult.openGuide) _openGuide();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The default engine or its voice may have changed in Settings.
      _refreshEngine();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tts.stopSynthesis();
    tts.nativeTts?.audioPlayer.dispose();
    _controller.dispose();
    _textFocus.dispose();
    _scroll.dispose();
    _previewing.dispose();
    _progressBar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The controls take the chosen voice's colour (purple for the System
    // voice); the header and the voice sheet keep the base theme.
    final ThemeData voiceTheme = nkVoiceTheme(
      Theme.of(context),
      _voice.isSystem ? null : _voice.color,
    );
    _tokens = voiceTheme.extension<NkTokens>()!;
    _controller.highlightColor = _tokens.highlight;
    // Read above the Scaffold: inside its body the keyboard is already
    // taken off, so the inset there is always 0.
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return GestureDetector(
      // A tap outside the text hides the keyboard. It unfocuses the field
      // itself: unfocusing the page's scope left the field as the scope's last
      // focus, and closing a dialog or the voice sheet focused it again.
      onTap: () => _textFocus.unfocus(),
      child: NewPage.createScaffoldView(
        appBarTitle: Header(widget.switchLanguage, theme: widget.theme),
        body: AnimatedTheme(
          data: voiceTheme,
          duration: const Duration(milliseconds: 200),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // On a short screen (or with the keyboard up on a small phone)
              // the text card keeps a usable height and the page scrolls.
              final bool roomy = constraints.maxHeight >= 440;
              // While typing there, the text card and Räägi share the height
              // above the keyboard (gap 10 + button 52 + padding 10 + 8 to
              // spare), and the page is scrolled to them, so the button stays
              // in sight without scrolling by hand.
              final double cardHeight =
                  keyboard > 0
                      ? (constraints.maxHeight - 80).clamp(96.0, 400.0)
                      : 220;
              if (!roomy && keyboard > 0 && keyboard != _lastKeyboard) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scroll.hasClients) {
                    _scroll.jumpTo(_scroll.position.maxScrollExtent);
                  }
                });
              }
              _lastKeyboard = keyboard;
              // From 720 px, the website's desktop layout (proposal B6).
              if (roomy && constraints.maxWidth >= 720) {
                return _wideLayout();
              }
              final Widget content = Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._statusLine(),
                        _voiceCard(),
                        const SizedBox(height: 10),
                        _speedControl(),
                        const SizedBox(height: 10),
                        roomy
                            ? Expanded(child: _textCard())
                            : SizedBox(height: cardHeight, child: _textCard()),
                        ..._progress(),
                        const SizedBox(height: 10),
                        _buttons(),
                      ],
                    ),
                  ),
                ),
              );
              return roomy
                  ? content
                  : SingleChildScrollView(controller: _scroll, child: content);
            },
          ),
        ),
      ),
    );
  }

  // Voices on the left, the rest on the right, as on neurokone.ee.
  Widget _wideLayout() {
    final NkTokens t = _tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 0, 6),
                    child: Text(
                      l.voice,
                      style: TextStyle(fontSize: 12.5, color: t.muted),
                    ),
                  ),
                  VoiceGrid(
                    current: _voice,
                    systemSubtitle: _systemSubtitle,
                    previewing: _previewing,
                    onPreview: _preview,
                    onChoose: _choose,
                    tileColor: t.card,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._statusLine(),
                _speedControl(),
                const SizedBox(height: 10),
                Expanded(child: _textCard()),
                ..._progress(),
                const SizedBox(height: 10),
                _buttons(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _statusLine() => [
    if (_status != null && _status!.signature != _dismissedStatus) ...[
      EngineStatusLine(
        status: _status!,
        onAction: _openGuide,
        onDismiss: _dismissStatus,
      ),
      const SizedBox(height: 10),
    ],
  ];

  Widget _speedControl() =>
      _systemSpeedOnly
          ? SystemSpeedNote(
            onOpen: Platform.isAndroid ? _openTtsSettings : null,
          )
          : SpeedControl(
            value: _speed,
            decimalSeparator: l.localeName == 'et' ? ',' : '.',
            onChanged: (v) => setState(() => _speed = v),
          );

  List<Widget> _progress() => [
    if (_state == PlayState.speaking) ...[
      const SizedBox(height: 10),
      AnimatedBuilder(
        animation: _progressBar,
        builder:
            (context, _) => LinearProgressIndicator(
              value: _progressBar.value,
              minHeight: 3,
              borderRadius: BorderRadius.circular(2),
              semanticsLabel: l.speak,
            ),
      ),
    ],
  ];

  // The current voice; opens the voice sheet.
  Widget _voiceCard() {
    final NkTokens t = _tokens;
    final String name = _voice.isSystem ? l.system : _voice.name;
    return Semantics(
      button: true,
      label: '${l.voice}: $name',
      hint: l.chooseVoice,
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openVoiceSheet,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                VoiceAvatar(_voice, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l.voice,
                        style: TextStyle(fontSize: 12.5, color: t.muted),
                      ),
                      Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: t.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 28,
                  color: t.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openVoiceSheet() async {
    // Otherwise the keyboard comes back when the sheet closes.
    _textFocus.unfocus();
    final Voice? chosen = await showVoiceSheet(
      context,
      current: _voice,
      systemSubtitle: _systemSubtitle,
      previewing: _previewing,
      onPreview: _preview,
    );
    if (_previewing.value != null) _stopPlayback();
    if (chosen != null && mounted) _choose(chosen);
  }

  Future<void> _choose(Voice voice) async {
    setState(() => _voice = voice);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_voiceKey, voice.name);
  }

  // Plays [vars.voiceSample] in [voice]; a second tap stops it.
  Future<void> _preview(Voice voice) async {
    final bool same = _previewing.value == voice;
    _stopPlayback();
    if (same) return;
    final int run = ++_run;
    _previewing.value = voice;
    try {
      await tts.speak(
        vars.voiceSample(voice.name),
        _speed,
        false,
        voice.speakerId,
      );
    } on TtsException catch (e) {
      if (mounted && run == _run) _showFailure(e);
    } finally {
      if (run == _run) _previewing.value = null;
    }
  }

  // The text, with a toolbar under it (proposal B1).
  Widget _textCard() {
    final NkTokens t = _tokens;
    final bool busy = _state != PlayState.idle;
    return Card(
      key: _textCardKey,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(nkCardRadius),
        side:
            _textFocus.hasFocus
                ? BorderSide(color: t.accent, width: 2)
                : BorderSide.none,
      ),
      child: Column(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _textFocus,
              readOnly: busy,
              expands: true,
              maxLines: null,
              minLines: null,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(fontSize: 17, height: 1.45, color: t.ink),
              decoration: InputDecoration(
                hintText: l.hint,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              ),
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: t.line,
            indent: 12,
            endIndent: 12,
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) => _toolbar(value.text, busy),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(String value, bool busy) {
    final NkTokens t = _tokens;
    final int n = value.characters.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          if (value.isEmpty)
            IconButton(
              tooltip: l.paste,
              onPressed: busy ? null : _paste,
              icon: const Icon(Icons.content_paste_rounded),
            )
          else ...[
            IconButton(
              tooltip: l.copyText,
              onPressed: _copy,
              icon: const Icon(Icons.copy_rounded),
            ),
            IconButton(
              tooltip: l.clearText,
              onPressed: busy ? null : _controller.clear,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text(
              l.characters(n),
              style: TextStyle(fontSize: 13, color: t.counter),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _paste() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? pasted = data?.text;
    if (pasted == null || pasted.isEmpty) return;
    _controller.value = TextEditingValue(
      text: pasted,
      selection: TextSelection.collapsed(offset: pasted.length),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    // Android 13+ shows its own confirmation; a second one would sit
    // underneath it.
    if (await PlatformInfo.systemConfirmsCopy() || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.copied), margin: _snackMargin));
  }

  // One button: Räägi → Sünteesin… → Peata (proposal B3).
  Widget _mainButton() {
    final (
      Widget icon,
      String label,
      VoidCallback? onPressed,
    ) = switch (_state) {
      PlayState.idle => (
        const Icon(Icons.play_arrow_rounded),
        l.speak,
        _hasText && !_sharing ? _speak : null,
      ),
      PlayState.preparing => (
        SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: _tokens.onFill,
          ),
        ),
        l.synthesizing,
        _stopPlayback,
      ),
      PlayState.speaking => (
        const Icon(Icons.stop_rounded),
        l.stop,
        _stopPlayback,
      ),
    };
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: Text(label),
      ),
    );
  }

  // Räägi, and beside it the share button for the in-app voices (B7).
  Widget _buttons() {
    if (_voice.isSystem || Platform.isMacOS) return _mainButton();
    return Row(
      children: [
        Expanded(child: _mainButton()),
        const SizedBox(width: 10),
        _shareButton(),
      ],
    );
  }

  Widget _shareButton() {
    final NkTokens t = _tokens;
    final bool enabled = _hasText && _state == PlayState.idle && !_sharing;
    return SizedBox.square(
      key: _shareKey,
      dimension: 52,
      child: IconButton.filled(
        tooltip: l.shareAudio,
        onPressed: enabled ? _share : null,
        style: IconButton.styleFrom(
          backgroundColor: t.fill,
          foregroundColor: t.onFill,
          disabledBackgroundColor: t.line,
          disabledForegroundColor: t.muted,
        ),
        icon:
            _sharing
                ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: t.muted,
                  ),
                )
                : Icon(
                  Platform.isIOS
                      ? Icons.ios_share_rounded
                      : Icons.share_rounded,
                ),
      ),
    );
  }

  // Renders the text into one WAV file and opens the share sheet. The first
  // time, the terms of use must be accepted first.
  Future<void> _share() async {
    _textFocus.unfocus();
    // From the button's context, so the dialog takes the voice's colour.
    if (!await confirmVoiceTerms(_shareKey.currentContext ?? context)) return;
    if (!mounted) return;
    final Voice voice = _voice;
    // Where the sheet points from on an iPad.
    final RenderBox? box =
        _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final Rect? origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _sharing = true);
    try {
      final Directory dir = await getTemporaryDirectory();
      final String path = '${dir.path}/neurokone-${vars.voiceSlug(voice)}.wav';
      await tts.renderToWav(_controller.text, _speed, voice.speakerId, path);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'audio/wav')],
          sharePositionOrigin: origin,
        ),
      );
    } on TtsException catch (e) {
      if (mounted) _showFailure(e, retry: _share);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  //Executes the text-to-speech.
  Future<void> _speak() async {
    _stopPlayback();
    _textFocus.unfocus();
    final int run = ++_run;
    _progressBar.value = 0;
    setState(() => _state = PlayState.preparing);
    try {
      await tts.speak(
        _controller.text,
        _speed,
        _voice.isSystem,
        _voice.isSystem ? null : _voice.speakerId,
        onStart: () {
          if (mounted && run == _run) {
            setState(() => _state = PlayState.speaking);
          }
        },
        onProgress: (from, to, duration, range) {
          if (!mounted || run != _run) return;
          _controller.highlight = range;
          // Only ever forward: an engine's real position may lag behind
          // the estimate.
          if (to <= _progressBar.value) return;
          if (_progressBar.value < from) _progressBar.value = from;
          _progressBar.animateTo(to, duration: duration, curve: Curves.linear);
        },
      );
    } on TtsException catch (e) {
      if (mounted && run == _run) _showFailure(e, retry: _speak);
    } finally {
      if (mounted && run == _run) {
        setState(() => _state = PlayState.idle);
        _controller.highlight = null;
      }
    }
  }

  // Stops whatever is playing: the text or a sample.
  void _stopPlayback() {
    if (mounted) ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    tts.stopSynthesis();
    _run++;
    _previewing.value = null;
    _controller.highlight = null;
    if (_state != PlayState.idle) setState(() => _state = PlayState.idle);
  }

  // Snackbars float above the main button instead of covering it.
  static const EdgeInsets _snackMargin = EdgeInsets.fromLTRB(12, 0, 12, 72);

  // Names the cause and offers what helps (proposal B3).
  void _showFailure(TtsException e, {VoidCallback? retry}) {
    final SnackBarAction? retryAction =
        retry == null ? null : SnackBarAction(label: l.retry, onPressed: retry);
    final SnackBarAction? settingsAction =
        Platform.isAndroid
            ? SnackBarAction(label: l.openSettings, onPressed: _openTtsSettings)
            : null;
    final (String message, SnackBarAction? action) = switch (e.failure) {
      TtsFailure.nothingToRead => (l.errNothing, null),
      TtsFailure.modelLoad => (l.errModel, null),
      TtsFailure.memory => (l.errMemory, retryAction),
      TtsFailure.audio => (l.errAudio, retryAction),
      TtsFailure.storage => (l.errStorage, null),
      TtsFailure.systemNoEstonian => (l.errNoEstonian, settingsAction),
      TtsFailure.systemDataMissing => (l.errDataMissing, settingsAction),
      TtsFailure.systemNeedsNetwork => (l.errNetwork, retryAction),
      TtsFailure.systemNotResponding => (l.errNotResponding, retryAction),
      TtsFailure.other => (l.errOther(e.code ?? '?'), retryAction),
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        // With an action it stays until dismissed (Flutter's default, for
        // people who need longer to reach it), so it gets a close icon.
        SnackBar(
          content: Text(message),
          action: action,
          showCloseIcon: true,
          margin: _snackMargin,
          duration: const Duration(seconds: 6),
        ),
      );
  }

  Future<void> _dismissStatus() async {
    final String? signature = _status?.signature;
    if (signature == null) return;
    setState(() => _dismissedStatus = signature);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_statusDismissedKey, signature);
  }

  // The setup guide (C1). It can change the engine's voice, so the status
  // line is read again on the way back.
  Future<void> _openGuide() async {
    await Navigator.pushNamed(context, 'guide');
    _refreshEngine();
  }

  Future<void> _openTtsSettings() => PlatformInfo.openTtsSettings();
}
