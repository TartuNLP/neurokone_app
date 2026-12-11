import 'package:flutter/material.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

const String websiteUrl = 'https://tartunlp.ai';
const String privacyPolicyUrl = 'https://tartunlp.ai/data-protection-policy';
const String feedbackUrl = 'https://github.com/TartuNLP/neurokone_app/issues';

/// Opens [url] outside the app. If nothing can, a snackbar says so instead of
/// the exception the old menu threw.
Future<void> openLink(BuildContext context, String url) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String failed = AppLocalizations.of(context).linkFailed;
  bool opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(failed), showCloseIcon: true));
  }
}
