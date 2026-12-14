import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/engine_status.dart';
import 'package:neurokone/ui/logo.dart';
import 'package:neurokone/ui/platform_info.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:neurokone/ui/voice_avatar.dart';
import 'package:neurokone/variables.dart' as vars;

/// What the welcome asks the main page to do next.
enum WelcomeResult { done, openGuide }

/// The welcome on first launch (proposal C2): two pages, by swipe or button,
/// over the ten voices drifting behind a frosted layer. The logo stays on the
/// open background.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  final PageController _pages = PageController();
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  )..repeat();
  int _page = 0;

  // Whether Neurokõne is already the system voice; null until known.
  EngineStatus? _status;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _drift.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    EngineStatus? status;
    if (Platform.isAndroid) {
      final String? engine = await PlatformInfo.defaultEngine();
      if (engine == vars.bundleID) {
        status = EngineStatus(
          EngineStatusKind.ours,
          voice: await PlatformInfo.engineVoice() ?? vars.voices.first.name,
        );
      } else if (engine != null && engine.isNotEmpty) {
        status = EngineStatus(
          EngineStatusKind.other,
          engineLabel: await PlatformInfo.engineLabel(engine) ?? engine,
        );
      }
    } else if (await EngineStatus.appleVoicesRegistered(FlutterTts())) {
      status = const EngineStatus(EngineStatusKind.apple);
    }
    if (mounted) setState(() => _status = status);
  }

  void _close(WelcomeResult result) => Navigator.pop(context, result);

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final bool set = _status?.kind == EngineStatusKind.ours;
    final List<Widget> buttons = switch (_page) {
      0 => [
        _primary(
          l.next,
          () => _pages.animateToPage(
            1,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          ),
        ),
        _secondary(l.skip, () => _close(WelcomeResult.done)),
      ],
      _ when !Platform.isAndroid => [
        _primary(l.next, () => _close(WelcomeResult.done)),
        _secondary(l.openGuide, () => _close(WelcomeResult.openGuide)),
      ],
      _ when set => [_primary(l.next, () => _close(WelcomeResult.done))],
      _ => [
        _primary(l.setUpSystemVoice, () => _close(WelcomeResult.openGuide)),
        _secondary(l.later, () => _close(WelcomeResult.done)),
      ],
    };
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(child: _DriftingVoices(drift: _drift)),
          ),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (page) => setState(() => _page = page),
                    children: [_intro(context), _system(context)],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _Frost(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: buttons,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Page 1: what Neurokõne is.
  Widget _intro(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    return _pageBody(
      context,
      top: const NkLogo(width: 210),
      title: l.welcomeTitle,
      text: l.welcomeText,
      index: 0,
    );
  }

  // Page 2: the voices outside the app.
  Widget _system(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final EngineStatus? status = _status;
    return _pageBody(
      context,
      title: l.welcomeSystemTitle,
      text: Platform.isAndroid ? l.welcomeSystemText : l.welcomeAppleText,
      status: status == null ? null : EngineStatusLine(status: status),
      index: 1,
    );
  }

  Widget _pageBody(
    BuildContext context, {
    Widget? top,
    required String title,
    required String text,
    Widget? status,
    required int index,
  }) {
    final NkTokens t = NkTokens.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (top != null) ...[top, const SizedBox(height: 18)],
              _Frost(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                child: Column(
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                          color: t.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15.5,
                        height: 1.5,
                        color: t.muted,
                      ),
                    ),
                    if (status != null) ...[const SizedBox(height: 14), status],
                    const SizedBox(height: 16),
                    ExcludeSemantics(child: _dots(context, index)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dots(BuildContext context, int index) {
    final NkTokens t = NkTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < 2; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 20 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == index ? t.fill : t.muted.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }

  Widget _primary(String label, VoidCallback onPressed) => SizedBox(
    height: 52,
    child: FilledButton(onPressed: onPressed, child: Text(label)),
  );

  Widget _secondary(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: SizedBox(
      height: 48,
      child: TextButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

/// A layer a shade darker than the background, blurring what passes behind
/// it, so a drifting avatar never makes the text harder to read.
class _Frost extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const _Frost({required this.child, required this.padding});

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color frost =
        dark ? const Color(0xFF0D0D0F) : const Color(0xFFEDEDF1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          width: double.infinity,
          color: frost.withValues(alpha: 0.86),
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// The ten voices drifting slowly over the whole screen. They stay where
/// they are when the page turns; only the content slides.
class _DriftingVoices extends StatelessWidget {
  final Animation<double> drift;

  const _DriftingVoices({required this.drift});

  // Where each voice sits (fractions of the screen) and its size, laid out on
  // a 300 × 640 phone in the mockup.
  static const List<(String, double, double, double)> _places = [
    ('Albert', 14, 40, 44),
    ('Mari', 168, 36, 28),
    ('Kalev', 232, 196, 50),
    ('Indrek', 72, 206, 24),
    ('Liivika', -12, 262, 38),
    ('Külli', 240, 318, 36),
    ('Meelis', 36, 452, 30),
    ('Tambet', 196, 486, 46),
    ('Peeter', 116, 560, 24),
    ('Vesta', 248, 584, 30),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final double scale = math.min(box.maxWidth / 300, 1.6);
        return AnimatedBuilder(
          animation: drift,
          builder:
              (context, _) => Stack(
                clipBehavior: Clip.none,
                children: [
                  for (int i = 0; i < _places.length; i++)
                    _avatar(i, box, scale),
                ],
              ),
        );
      },
    );
  }

  Widget _avatar(int i, BoxConstraints box, double scale) {
    final (String name, double x0, double y0, double size) = _places[i];
    final Voice voice = vars.voices.firstWhere((v) => v.name == name);
    // A slow loop of a few pixels each, at its own pace.
    final double phase = drift.value * 2 * math.pi * (1 + i % 4) + i;
    final double dx = math.sin(phase) * 7 * (i.isEven ? 1 : -1);
    final double dy = math.cos(phase * 0.8) * 9;
    final double x = x0 / 300 * box.maxWidth + dx;
    final double y = y0 / 640 * box.maxHeight + dy;
    return Positioned(
      left: x,
      top: y,
      child: VoiceAvatar(voice, size: size * scale),
    );
  }
}
