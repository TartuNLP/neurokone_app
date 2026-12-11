import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/links.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where questions about the terms and commercial use go.
const String termsContactEmail = 'ping@tartunlp.ai';

/// Set once the terms have been accepted.
const String voiceTermsKey = 'voice_terms_accepted';

/// Whether a voice clip may be shared: the terms of use are asked for
/// before the first share. Agreeing is remembered; Cancel, Back or a
/// tap outside is not, so the terms come back the next time. The dialog
/// takes its colours from [context]'s theme.
Future<bool> confirmVoiceTerms(BuildContext context) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(voiceTermsKey) ?? false) return true;
  if (!context.mounted) return false;
  final bool agreed =
      await showDialog<bool>(
        context: context,
        builder: (context) => const TermsDialog(),
      ) ??
      false;
  if (agreed) await prefs.setBool(voiceTermsKey, true);
  return agreed;
}

/// The terms with a checkbox; Agree pops true once it is ticked.
class TermsDialog extends StatefulWidget {
  const TermsDialog({super.key});

  @override
  State<TermsDialog> createState() => _TermsDialogState();
}

class _TermsDialogState extends State<TermsDialog> {
  bool _ticked = false;

  late final TapGestureRecognizer _email =
      TapGestureRecognizer()
        ..onTap = () => openLink(context, 'mailto:$termsContactEmail');

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = Theme.of(context).extension<NkTokens>()!;
    return AlertDialog(
      title: Text(l.termsTitle),
      // Wide enough to read on a tablet, not across all of it.
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Only the terms scroll: the checkbox stays in sight.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.termsIntro),
                    const SizedBox(height: 8),
                    _bullet(l.termsCommercial),
                    _bullet(l.termsImmoral),
                    _bullet(l.termsPolitical),
                    const SizedBox(height: 4),
                    _contact(l.termsContact(termsContactEmail), t.accent),
                  ],
                ),
              ),
            ),
            Divider(height: 24, color: t.line),
            // The label toggles the box too, and is read out with it.
            MergeSemantics(
              child: InkWell(
                onTap: () => setState(() => _ticked = !_ticked),
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Checkbox(
                      value: _ticked,
                      onChanged: (v) => setState(() => _ticked = v ?? false),
                    ),
                    const SizedBox(width: 4),
                    Expanded(child: Text(l.termsCheckbox)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _ticked ? () => Navigator.pop(context, true) : null,
          child: Text(l.agree),
        ),
      ],
    );
  }

  Widget _bullet(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [const Text('•  '), Expanded(child: Text(text))],
    ),
  );

  // The sentence with its e-mail address as a link.
  Widget _contact(String sentence, Color linkColor) {
    final int at = sentence.indexOf(termsContactEmail);
    if (at < 0) return Text(sentence);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: sentence.substring(0, at)),
          TextSpan(
            text: termsContactEmail,
            recognizer: _email,
            style: TextStyle(
              color: linkColor,
              decoration: TextDecoration.underline,
              decorationColor: linkColor,
            ),
          ),
          TextSpan(text: sentence.substring(at + termsContactEmail.length)),
        ],
      ),
    );
  }
}
