import 'package:flutter_test/flutter_test.dart';
import 'package:neurokone/synth/text_encoder.dart';

void main() {
  test('symbol table is the 44-entry cross-platform contract', () {
    // Must stay identical to Encoder.java, Encoder.swift and
    // tools/models/common.py (asserted there against estonian_mapper.json).
    expect(Encoder.SYMBOLS.length, 44);
    expect(Encoder.SYMBOLS.first, 'pad');
    expect(Encoder.SYMBOLS.last, 'eos');
    expect(Encoder.SYMBOLS.indexOf('š'), 30);
    expect(Encoder.SYMBOLS.indexOf('ž'), 42);
  });

  test(
    'textToIds maps known characters, drops unknown ones, ends with eos',
    () {
      final encoder = Encoder();
      expect(Encoder.eosId, 43);
      expect(encoder.textToIds('tere.'), [31, 15, 28, 15, 7, 43]);
      // Unknown characters are skipped, not crashed on.
      expect(encoder.textToIds('t#e'), [31, 15, 43]);
      // Nothing to say: no eos either.
      expect(encoder.textToIds(''), isEmpty);
      expect(encoder.textToIds('#'), isEmpty);
    },
  );

  test('textToIds matches tools/models/common.py encode()', () {
    // Same vectors are checked against Encoder.java and Encoder.swift.
    final encoder = Encoder();
    // dart format off
    const vectors = {
      'kas sa kuuled mind selgelt?': [21, 11, 29, 2, 29, 11, 2, 21, 32, 32, 22, 15, 14, 2, 23, 19, 24, 14, 2, 29, 15, 22, 17, 15, 22, 31, 10, 43],
      'šokolaad ja žürii, õun ja ämber!': [30, 25, 21, 25, 22, 11, 11, 14, 2, 20, 11, 2, 42, 38, 28, 19, 19, 6, 2, 35, 32, 24, 2, 20, 11, 2, 36, 23, 12, 15, 28, 3, 43],
      'palun oota': [26, 11, 22, 32, 24, 2, 25, 25, 31, 11, 43],
      '"üks" - kaks; kolm: neli.': [4, 38, 21, 29, 4, 2, 1, 2, 21, 11, 21, 29, 9, 2, 21, 25, 22, 23, 8, 2, 24, 15, 22, 19, 7, 43],
      // Unknown symbols are dropped everywhere (not mapped to pad), as in
      // training; the emoji is two UTF-16 units in Java, one symbol here.
      '§ tere 🙂 tulemast #.': [2, 31, 15, 28, 15, 2, 2, 31, 32, 22, 15, 23, 11, 29, 31, 2, 7, 43],
      'kass€': [21, 11, 29, 29, 43],
    };
    // dart format on
    vectors.forEach((text, ids) => expect(encoder.textToIds(text), ids));
  });
}
