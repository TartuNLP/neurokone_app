import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurokone/l10n/app_localizations.dart';
import 'package:neurokone/ui/terms_dialog.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A "share" button that asks for the terms; returns the answers it gets.
Future<List<bool>> pumpShare(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
}) async {
  final List<bool> answers = [];
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: nkTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () async => answers.add(await confirmVoiceTerms(context)),
                child: const Text('share'),
              ),
        ),
      ),
    ),
  );
  return answers;
}

Future<void> share(WidgetTester tester) async {
  await tester.tap(find.text('share'));
  await tester.pumpAndSettle();
}

bool agreeEnabled(WidgetTester tester, String label) =>
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, label))
        .onPressed !=
    null;

Future<bool?> stored() async =>
    (await SharedPreferences.getInstance()).getBool(voiceTermsKey);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the first share asks, and Cancel asks again next time', (
    tester,
  ) async {
    final List<bool> answers = await pumpShare(tester);

    await share(tester);
    expect(find.text('Terms of use'), findsOneWidget);
    expect(find.text('immoral or unethical purposes;'), findsOneWidget);
    expect(
      find.textContaining('ping@tartunlp.ai', findRichText: true),
      findsOneWidget,
    );
    expect(agreeEnabled(tester, 'Agree'), isFalse);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(find.text('Terms of use'), findsNothing);
    expect(await stored(), isNull);

    await share(tester);
    expect(find.text('Terms of use'), findsOneWidget);
    // Unticked again.
    expect(agreeEnabled(tester, 'Agree'), isFalse);
  });

  testWidgets('Agree needs the tick and is remembered', (tester) async {
    final List<bool> answers = await pumpShare(tester);

    await share(tester);
    await tester.tap(
      find.text('I have read the terms of use and agree to them'),
    );
    await tester.pump();
    expect(agreeEnabled(tester, 'Agree'), isTrue);

    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(await stored(), isTrue);

    await share(tester);
    expect(answers, [true, true]);
    expect(find.text('Terms of use'), findsNothing);
  });

  testWidgets('an earlier acceptance shares at once', (tester) async {
    SharedPreferences.setMockInitialValues({voiceTermsKey: true});
    final List<bool> answers = await pumpShare(tester);

    await share(tester);
    expect(answers, [true]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('shown in the language the app is in', (tester) async {
    await pumpShare(tester, locale: const Locale('et'));

    await share(tester);
    expect(find.text('Kasutustingimused'), findsOneWidget);
    expect(find.text('Mudeli kasutamine on keelatud:'), findsOneWidget);
    expect(find.text('Loobu'), findsOneWidget);
    expect(agreeEnabled(tester, 'Nõustun'), isFalse);
  });
}
