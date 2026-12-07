import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:neurokone/ui/logo.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/variables.dart' as vars;
import 'dart:io' show Platform;

import 'package:url_launcher/url_launcher.dart';

class Header extends StatelessWidget {
  final Function callback;
  final String _lang;

  const Header(this.callback, this._lang, {super.key});

  @override
  Widget build(BuildContext context) {
    double screenWidth = MediaQuery.of(context).size.width;
    return Semantics(
      explicitChildNodes: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          NkLogo(width: screenWidth < 370 ? screenWidth / 2.5 : null),
          const Spacer(),
          _languageButtons(context),
          _moreButton(context),
        ],
      ),
    );
  }

  //App language buttons: the current one in bold purple, as on the demo sites.
  _languageButtons(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _radioButton(context, 'ET', 'Eesti'),
        _radioButton(context, 'EN', 'English'),
      ],
    );
  }

  _radioButton(BuildContext context, String langCode, String language) {
    final NkTokens t = NkTokens.of(context);
    final bool selected = _lang == language;
    return Semantics(
      excludeSemantics: true,
      container: true,
      label: vars.langs[_lang]![language],
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: t.muted,
          disabledForegroundColor: t.accent,
          textStyle: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 15,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        onPressed: selected ? null : () => callback(language),
        child: Text(langCode),
      ),
    );
  }

  //Button that opens the 'More' menu
  _moreButton(BuildContext context) {
    return Semantics(
      label: vars.langs[_lang]!['more'],
      excludeSemantics: true,
      child: PopupMenuButton<String>(
        initialValue: vars.langs[_lang]!['more'],
        enabled: ModalRoute.of(context)?.settings.name == 'home',
        icon: Icon(
          Platform.isAndroid
              ? Icons.more_vert_rounded
              : Icons.more_horiz_rounded,
          color: NkTokens.of(context).muted,
        ),
        onSelected: (value) => _handleClick(value, context),
        itemBuilder: (BuildContext context) {
          return _getPages(context).map((String choice) {
            return PopupMenuItem<String>(
              value: choice,
              child: Text(choice),
            );
          }).toList();
        },
      ),
    );
  }

  //'More' menu items
  Set<String> _getPages(BuildContext context) {
    Set<String> out = {};
    List<String> options = Platform.isAndroid
        ? ['TTS settings', 'instructions', 'privacy policy']
        : ['instructions', 'privacy policy'];
    for (String option in options) {
      out.add(vars.langs[_lang]![option]!);
    }
    return out;
  }

  //Route to take when selected an option in 'More' menu
  void _handleClick(String value, BuildContext context) async {
    Map<String, String> strings = vars.langs[_lang]!;
    if (value == strings['TTS settings']!) {
      await const AndroidIntent(action: 'com.android.settings.TTS_SETTINGS')
          .launch();
    } else if (value == strings['instructions']!) {
      await Navigator.pushNamed(context, 'instructions');
    } else if (value == strings['privacy policy']!) {
      if (!await launchUrl(
          Uri.parse('https://tartunlp.ai/data-protection-policy'))) {
        throw Exception('Could not load privacy policy.');
      }
    }
  }
}
