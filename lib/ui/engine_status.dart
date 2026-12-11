import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/synth/tts.dart';
import 'package:neurokone/ui/platform_info.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/variables.dart' as vars;

enum EngineStatusKind {
  /// Android: Neurokõne is the default speech engine.
  ours,

  /// Android: another engine is.
  other,

  /// iOS / macOS: the ten voices are registered with the system.
  apple,
}

/// Whether Neurokõne is the system voice (proposal B5).
@immutable
class EngineStatus {
  final EngineStatusKind kind;

  /// [EngineStatusKind.other]: the engine's display name.
  final String? engineLabel;

  /// [EngineStatusKind.ours]: the voice chosen in the engine's settings.
  final String? voice;

  const EngineStatus(this.kind, {this.engineLabel, this.voice});

  /// What a dismissal remembers: the line comes back when this changes.
  String get signature => '${kind.name}|${engineLabel ?? ''}|${voice ?? ''}';

  /// Null when there's nothing to say: no engine known yet, or (iOS, macOS)
  /// the voices aren't registered.
  static Future<EngineStatus?> load(Tts tts) async {
    try {
      if (Platform.isAndroid) {
        final String package = tts.engine;
        if (package.isEmpty) return null;
        if (package == vars.bundleID) {
          return EngineStatus(
            EngineStatusKind.ours,
            voice: await PlatformInfo.engineVoice() ?? vars.voices.first.name,
          );
        }
        return EngineStatus(
          EngineStatusKind.other,
          engineLabel: await PlatformInfo.engineLabel(package) ?? package,
        );
      }
      if (Platform.isIOS || Platform.isMacOS) {
        // iOS can't tell an app which voice Spoken Content uses, so this is
        // all the line can say.
        return await appleVoicesRegistered(tts.systemTts)
            ? const EngineStatus(EngineStatusKind.apple)
            : null;
      }
    } catch (_) {
      // No line rather than a wrong one.
    }
    return null;
  }

  /// Whether the ten voices are registered with iOS or macOS. Apple ships no
  /// Estonian voice of its own, so an Estonian voice with one of our names is
  /// ours.
  static Future<bool> appleVoicesRegistered(FlutterTts tts) async {
    final List<dynamic>? voices = await tts.getVoices;
    final Set<String> names = {for (final v in vars.voices) v.name};
    return voices?.any(
          (v) =>
              v is Map &&
              names.contains(v['name']) &&
              '${v['locale']}'.toLowerCase().startsWith('et'),
        ) ??
        false;
  }
}

/// The coloured line at the top of the main screen.
class EngineStatusLine extends StatelessWidget {
  final EngineStatus status;

  /// "Seadista" / "Juhend": opens the guide. Without it, no button.
  final VoidCallback? onAction;

  /// The ✕. Without it (the welcome, C2), the line can't be hidden.
  final VoidCallback? onDismiss;

  const EngineStatusLine({
    super.key,
    required this.status,
    this.onAction,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final NkTokens t = NkTokens.of(context);
    final AppLocalizations l = AppLocalizations.of(context);
    final (
      Color bg,
      Color fg,
      IconData icon,
      String message,
      String? action,
    ) = switch (status.kind) {
      EngineStatusKind.ours => (
        t.okBackground,
        t.okForeground,
        Icons.check_rounded,
        l.statusOurs(status.voice ?? ''),
        null,
      ),
      EngineStatusKind.other => (
        t.warnBackground,
        t.warnForeground,
        Icons.warning_rounded,
        l.statusOther(status.engineLabel ?? ''),
        l.setUp,
      ),
      EngineStatusKind.apple => (
        t.infoBackground,
        t.infoForeground,
        Icons.info_outline_rounded,
        l.statusApple,
        l.guide,
      ),
    };
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(nkCardRadius),
      ),
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          ExcludeSemantics(child: Icon(icon, size: 18, color: fg)),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                message,
                style: TextStyle(fontSize: 13.5, height: 1.3, color: fg),
              ),
            ),
          ),
          if (action != null && onAction != null)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: fg,
                  side: BorderSide(color: fg),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Text(action),
              ),
            ),
          if (onDismiss != null)
            IconButton(
              onPressed: onDismiss,
              tooltip: l.hide,
              icon: Icon(Icons.close_rounded, size: 18, color: fg),
            ),
        ],
      ),
    );
  }
}
