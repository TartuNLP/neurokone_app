import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';
import 'package:neurokone/ui/voice_avatar.dart';
import 'package:neurokone/variables.dart' as vars;

/// The voice picker (proposal B2): the System voice first, then the ten
/// voices in alphabetical order, as on neurokone.ee, each with a sample.
/// Returns the chosen voice, or null when dismissed.
Future<Voice?> showVoiceSheet(
  BuildContext context, {
  required Voice current,
  required Map<String, String> text,
  required String systemSubtitle,
  required ValueListenable<Voice?> previewing,
  required ValueChanged<Voice> onPreview,
}) {
  return showModalBottomSheet<Voice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (context) => _VoiceSheet(
          current: current,
          text: text,
          systemSubtitle: systemSubtitle,
          previewing: previewing,
          onPreview: onPreview,
        ),
  );
}

class _VoiceSheet extends StatelessWidget {
  final Voice current;
  final Map<String, String> text;
  final String systemSubtitle;
  final ValueListenable<Voice?> previewing;
  final ValueChanged<Voice> onPreview;

  const _VoiceSheet({
    required this.current,
    required this.text,
    required this.systemSubtitle,
    required this.previewing,
    required this.onPreview,
  });

  @override
  Widget build(BuildContext context) {
    final NkTokens t = NkTokens.of(context);
    final List<Voice> voices = [...vars.voices]
      ..sort((a, b) => a.name.compareTo(b.name));
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      text['chooseVoice']!,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: text['close'],
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: t.muted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _tile(
              context,
              Voice.system,
              Row(
                children: [
                  const VoiceAvatar(Voice.system, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text['system']!,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          systemSubtitle,
                          style: TextStyle(fontSize: 12.5, color: t.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(10),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                const double gap = 8;
                final double width = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final Voice v in voices)
                      SizedBox(width: width, child: _voiceCard(context, v)),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              text['previewHint']!,
              style: TextStyle(fontSize: 12.5, color: t.muted),
            ),
          ],
        ),
      ),
    );
  }

  /// A choosable tile: tinted with the voice's own colour when it's the
  /// current one, with a border in the full colour.
  Widget _tile(
    BuildContext context,
    Voice voice,
    Widget child, {
    required EdgeInsets padding,
  }) {
    final NkTokens t = NkTokens.of(context);
    final bool chosen = voice == current;
    final RoundedRectangleBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(nkCardRadius),
      side: BorderSide(color: chosen ? voice.color : t.ground, width: 2),
    );
    return Semantics(
      selected: chosen,
      child: Material(
        color:
            chosen
                ? Color.alphaBlend(voice.color.withValues(alpha: 0.16), t.card)
                : t.ground,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => Navigator.pop(context, voice),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }

  Widget _voiceCard(BuildContext context, Voice v) {
    return _tile(
      context,
      v,
      Row(
        children: [
          VoiceAvatar(v, size: 32),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              v.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ),
          VoicePreviewButton(
            voice: v,
            previewing: previewing,
            onPressed: () => onPreview(v),
            text: text,
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(8, 2, 2, 2),
    );
  }
}

/// The round button beside a voice that plays its sample, or stops it while
/// [previewing] is that voice. The voice sheet and the engine's screen share it.
class VoicePreviewButton extends StatelessWidget {
  final Voice voice;
  final ValueListenable<Voice?> previewing;
  final VoidCallback onPressed;
  final Map<String, String> text;

  const VoicePreviewButton({
    super.key,
    required this.voice,
    required this.previewing,
    required this.onPressed,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final NkTokens t = NkTokens.of(context);
    return ValueListenableBuilder<Voice?>(
      valueListenable: previewing,
      builder: (context, playing, _) {
        final bool on = playing == voice;
        return IconButton(
          tooltip:
              on ? text['stopPreview'] : '${text['preview']}: ${voice.name}',
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: t.card,
            foregroundColor: t.accent,
            side: BorderSide(color: t.line),
          ),
          icon: Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded),
        );
      },
    );
  }
}
