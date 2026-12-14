import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/theme_choice.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An app that follows [choice], with a button that opens the dialog.
Future<void> pumpApp(
  WidgetTester tester,
  ThemeChoice choice, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ValueListenableBuilder<ThemeMode>(
      valueListenable: choice,
      builder:
          (context, mode, _) => MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: nkTheme(Brightness.light),
            darkTheme: nkTheme(Brightness.dark),
            themeMode: mode,
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () async {
                        final ThemeMode? chosen = await chooseThemeMode(
                          context,
                          choice.value,
                        );
                        if (chosen != null) await choice.choose(chosen);
                      },
                      child: const Text('theme'),
                    ),
              ),
            ),
          ),
    ),
  );
}

Future<void> choose(WidgetTester tester, String label) async {
  await tester.tap(find.text('theme'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Brightness brightness(WidgetTester tester) =>
    Theme.of(tester.element(find.text('theme'))).brightness;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('stored values map to modes and back', () {
    for (final ThemeMode mode in ThemeMode.values) {
      expect(themeModeFromPref(themeModeToPref(mode)), mode);
    }
    expect(themeModeFromPref(null), ThemeMode.system);
    expect(themeModeFromPref('sepia'), ThemeMode.system);
  });

  testWidgets('a choice applies at once and is remembered', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final ThemeChoice choice = ThemeChoice(ThemeMode.system);
    await pumpApp(tester, choice);
    expect(brightness(tester), Brightness.light);

    await choose(tester, 'Dark');
    expect(choice.value, ThemeMode.dark);
    expect(brightness(tester), Brightness.dark);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(themeKey), 'dark');

    // The dialog marks the current choice.
    await tester.tap(find.text('theme'));
    await tester.pumpAndSettle();
    final RadioGroup<ThemeMode> group = tester.widget(
      find.byType(RadioGroup<ThemeMode>),
    );
    expect(group.groupValue, ThemeMode.dark);
    await tester.tap(find.text('Same as device'));
    await tester.pumpAndSettle();

    // Back to the device's mode: nothing stored, follows the device.
    expect(choice.value, ThemeMode.system);
    expect(prefs.containsKey(themeKey), isFalse);
    expect(brightness(tester), Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(brightness(tester), Brightness.dark);
  });

  testWidgets('light holds when the device is dark', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final ThemeChoice choice = ThemeChoice(ThemeMode.system);
    await pumpApp(tester, choice);
    expect(brightness(tester), Brightness.dark);
    await choose(tester, 'Light');
    expect(brightness(tester), Brightness.light);
  });

  testWidgets('closing the dialog changes nothing', (tester) async {
    final ThemeChoice choice = ThemeChoice(ThemeMode.light);
    await pumpApp(tester, choice);
    await tester.tap(find.text('theme'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(choice.value, ThemeMode.light);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(themeKey), isFalse);
  });

  testWidgets('Estonian labels', (tester) async {
    await pumpApp(
      tester,
      ThemeChoice(ThemeMode.system),
      locale: const Locale('et'),
    );
    await tester.tap(find.text('theme'));
    await tester.pumpAndSettle();
    for (final String label in ['Teema', 'Seadme järgi', 'Hele', 'Tume']) {
      expect(find.text(label), findsOneWidget);
    }
  });
}
