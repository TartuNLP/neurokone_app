import 'package:flutter/material.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/links.dart';
import 'package:neurokone/ui/logo.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/variables.dart' as vars;
import 'package:package_info_plus/package_info_plus.dart';

/// Teave (proposal C3): the version, read from the app itself, and the links
/// that used to sit in the menu or nowhere.
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  // "1.9.3 (24)"; empty until read.
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(() => _version = '${info.version} (${info.buildNumber})');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final NkTokens t = NkTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.about)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Column(
                  children: [
                    const NkLogo(width: 190),
                    const SizedBox(height: 10),
                    Text(
                      _version.isEmpty ? '' : l.version(_version),
                      style: TextStyle(fontSize: 14, color: t.muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _row(
                    context,
                    l.website,
                    'tartunlp.ai',
                    Icons.open_in_new_rounded,
                    () => openLink(context, websiteUrl),
                  ),
                  Divider(height: 1, color: t.line),
                  _row(
                    context,
                    l.privacyPolicy,
                    'tartunlp.ai',
                    Icons.open_in_new_rounded,
                    () => openLink(context, privacyPolicyUrl),
                  ),
                  Divider(height: 1, color: t.line),
                  _row(
                    context,
                    l.licences,
                    l.licencesText,
                    Icons.chevron_right_rounded,
                    () => showLicensePage(
                      context: context,
                      applicationName: vars.appTitle,
                      applicationVersion: _version,
                    ),
                  ),
                  Divider(height: 1, color: t.line),
                  _row(
                    context,
                    l.feedback,
                    l.feedbackText,
                    Icons.open_in_new_rounded,
                    () => openLink(context, feedbackUrl),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String title,
    String subtitle,
    IconData icon,
    VoidCallback onTap,
  ) {
    final NkTokens t = NkTokens.of(context);
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
      title: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
      subtitle: Text(subtitle, style: TextStyle(color: t.muted)),
      trailing: Icon(icon, color: t.muted),
    );
  }
}
