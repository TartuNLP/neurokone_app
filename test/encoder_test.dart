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

  test('textToIds maps known characters and drops unknown ones', () {
    final encoder = Encoder();
    final ids = encoder.textToIds('tere.');
    expect(ids, [31, 15, 28, 15, 7]);
    // Unknown characters are skipped, not crashed on.
    expect(encoder.textToIds('t#e').length, 2);
  });
}
