import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/logo.dart';
import 'package:neurokone/ui/platform_info.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/theme_choice.dart';

enum _MenuItem { guide, theme, about, ttsSettings }

/// The main page's app bar: the logo, the language buttons and the menu.
class Header extends StatelessWidget {
  /// Called with 'et' or 'en'.
  final ValueChanged<String> switchLanguage;

  /// The theme chosen in the menu.
  final ThemeChoice theme;

  const Header(this.switchLanguage, {super.key, required this.theme});

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.sizeOf(context).width;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        NkLogo(width: screenWidth < 370 ? screenWidth / 2.5 : null),
        const Spacer(),
        _languageButton(context, 'et', 'ET'),
        _languageButton(context, 'en', 'EN'),
        _menu(context),
      ],
    );
  }

  // The current language in bold purple, as on the demo sites. Screen
  // readers hear the language's name and whether it's selected; the button
  // role comes from Flutter.
  Widget _languageButton(BuildContext context, String code, String short) {
    final NkTokens t = NkTokens.of(context);
    final AppLocalizations l = AppLocalizations.of(context);
    final bool selected = Localizations.localeOf(context).languageCode == code;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: selected ? t.accent : t.muted,
          textStyle: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 15,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        onPressed: selected ? () {} : () => switchLanguage(code),
        child: Text(
          short,
          semanticsLabel: code == 'et' ? l.languageEstonian : l.languageEnglish,
        ),
      ),
    );
  }

  Future<void> _chooseTheme(BuildContext context) async {
    final ThemeMode? mode = await chooseThemeMode(context, theme.value);
    if (mode != null) await theme.choose(mode);
  }

  // Juhend, Teema, Teave and, on Android, the system's speech settings (C3).
  Widget _menu(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final Color muted = NkTokens.of(context).muted;
    return PopupMenuButton<_MenuItem>(
      icon: Icon(
        Platform.isAndroid ? Icons.more_vert_rounded : Icons.more_horiz_rounded,
        color: muted,
      ),
      onSelected:
          (item) => switch (item) {
            _MenuItem.guide => Navigator.pushNamed(context, 'guide'),
            _MenuItem.theme => _chooseTheme(context),
            _MenuItem.about => Navigator.pushNamed(context, 'about'),
            _MenuItem.ttsSettings => PlatformInfo.openTtsSettings(),
          },
      itemBuilder:
          (context) => [
            PopupMenuItem(value: _MenuItem.guide, child: Text(l.guide)),
            PopupMenuItem(value: _MenuItem.theme, child: Text(l.theme)),
            PopupMenuItem(value: _MenuItem.about, child: Text(l.about)),
            if (Platform.isAndroid)
              PopupMenuItem(
                value: _MenuItem.ttsSettings,
                child: Row(
                  children: [
                    Flexible(child: Text(l.ttsSettings)),
                    const SizedBox(width: 8),
                    Icon(Icons.open_in_new_rounded, size: 18, color: muted),
                  ],
                ),
              ),
          ],
    );
  }
}
