import 'package:flutter_test/flutter_test.dart';
import 'package:neurokone/synth/processors.dart';
import 'package:neurokone/synth/text_encoder.dart';

void main() {
  final pre = Preprocessor();

  // The whole point of preprocessing: output must be expressible in the
  // model's 44-symbol alphabet (plus whitespace handled by the encoder).
  Future<void> expectEncodable(String input) async {
    final out = await pre.preprocess(input);
    final known = Encoder.SYMBOLS.toSet();
    for (final ch in out.toLowerCase().split('')) {
      expect(known.contains(ch), isTrue,
          reason: "'$ch' (from '$input' -> '$out') is not in the symbol table");
    }
  }

  test('plain text passes through encodable', () => expectEncodable('Tere, maailm!'));
  test('numbers are expanded to words', () async {
    final out = await pre.preprocess('Ostsin 3 õuna.');
    expect(out.contains('3'), isFalse);
    await expectEncodable('Ostsin 3 õuna.');
  });
  test('version codes expand with "punkt" (regression for c0ce279)', () async {
    final out = await pre.preprocess('Versioon 1.7.0 on väljas.');
    expect(' punkt '.allMatches(out).length, 2, reason: out);
    await expectEncodable('Versioon 1.7.0 on väljas.');
  });
  test('currency is expanded', () async {
    final out = await pre.preprocess('See maksab 5€.');
    expect(out.toLowerCase().contains('euro'), isTrue, reason: out);
    await expectEncodable('See maksab 5€.');
  });
  test('dates, abbreviations, symbols stay encodable', () async {
    await expectEncodable('Dr Tamm saabus 12. mail 2024 kell 18:30.');
    await expectEncodable('šokolaad ja žürii');
  });

  test('KNOWN GAP: emails are not expanded ("@" reaches the encoder)', () async {
    // Documents current behavior — the encoder silently drops '@', so
    // "info@ut.ee" is spoken as "info ut.ee". Tracked in docs/AUDIT.md.
    final out = await pre.preprocess('E-post: info@ut.ee');
    expect(out.contains('@'), isTrue);
  });

  // Inputs that used to throw somewhere in the three hand-kept processors
  // (Dart/Java/Swift). A throw here means a silent utterance on the engines.
  test('numbers beyond 64-bit are read digit by digit', () async {
    final out = await pre.preprocess('Konto 1234567890123456789012 on suletud');
    expect(out, contains('üks kaks kolm neli'));
    await expectEncodable('12345678901234567890.');
  });

  test('text starting with a {literal} block does not throw', () async {
    final out = await pre.preprocess('{x} tere');
    expect(out, contains('tere'));
  });

  test('a lone digit is read as a number, a lone letter is spelled', () async {
    expect(await pre.preprocess('1'), 'üks.');
    expect(await pre.preprocess('a'), 'aaa.');
  });

  test('punctuation-only sentences do not throw', () async {
    for (final s in ['.', ',', '...', '?!']) {
      await pre.preprocess(s);
    }
  });
}
