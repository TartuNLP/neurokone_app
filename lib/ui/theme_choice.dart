import 'package:flutter/material.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The theme chosen in the main page's menu: 'light' or 'dark'. Unset
/// follows the device.
const String themeKey = 'theme';

ThemeMode themeModeFromPref(String? value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

/// What [themeKey] holds for [mode]; null removes it.
String? themeModeToPref(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => null,
};

/// The theme chosen in the main page's menu, remembered under [themeKey].
/// The app listens to it; the menu reads and sets it.
class ThemeChoice extends ValueNotifier<ThemeMode> {
  ThemeChoice(super.value);

  Future<void> choose(ThemeMode mode) async {
    if (mode == value) return;
    value = mode;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = themeModeToPref(mode);
    if (stored == null) {
      await prefs.remove(themeKey);
    } else {
      await prefs.setString(themeKey, stored);
    }
  }
}

/// Asks for a theme; null if the dialog is closed without a choice.
Future<ThemeMode?> chooseThemeMode(BuildContext context, ThemeMode current) =>
    showDialog<ThemeMode>(
      context: context,
      builder: (context) => ThemeDialog(current: current),
    );

/// The device's mode, light or dark. A tap chooses and closes.
class ThemeDialog extends StatelessWidget {
  final ThemeMode current;

  const ThemeDialog({super.key, required this.current});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    return SimpleDialog(
      title: Text(l.theme),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 16),
      children: [
        RadioGroup<ThemeMode>(
          groupValue: current,
          onChanged: (mode) => Navigator.pop(context, mode),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (ThemeMode mode, String label) in [
                (ThemeMode.system, l.themeSystem),
                (ThemeMode.light, l.themeLight),
                (ThemeMode.dark, l.themeDark),
              ])
                RadioListTile<ThemeMode>(
                  value: mode,
                  title: Text(label),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
