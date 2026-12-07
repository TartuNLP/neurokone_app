import 'package:logger/logger.dart';
import 'package:flutter/material.dart';

class Encoder {
  Logger logger = Logger();
  static List<String> SYMBOLS = [
    'pad',
    '-',
    ' ',
    '!',
    '"',
    "'",
    ',',
    '.',
    ':',
    ';',
    '?',
    'a',
    'b',
    'c',
    'd',
    'e',
    'f',
    'g',
    'h',
    'i',
    'j',
    'k',
    'l',
    'm',
    'n',
    'o',
    'p',
    'q',
    'r',
    's',
    'š',
    't',
    'u',
    'v',
    'w',
    'õ',
    'ä',
    'ö',
    'ü',
    'x',
    'y',
    'z',
    'ž',
    'eos'
  ];
  static Map<String, int> SYMBOL_TO_ID = {};
  static final int eosId = SYMBOLS.indexOf('eos');

  Encoder() {
    for (int i = 0; i < SYMBOLS.length; i++) {
      SYMBOL_TO_ID[SYMBOLS[i]] = i;
    }
  }

  // Ends the sequence with eos, as training did (TensorFlowTTS
  // EstProcessor.text_to_sequence; eos had a 0-frame duration). Without it
  // the model treats the last real symbol as the end and clips it. Same in
  // Encoder.java and Encoder.swift.
  List<int> textToIds(String symbols) {
    List<int> sequence = [];
    for (String symbol in symbols.characters) {
      int? id = SYMBOL_TO_ID[symbol];
      if (id == null) {
        logger.d("symbolsToSequence: id is not found for $symbol");
      } else {
        sequence.add(id);
      }
    }
    if (sequence.isNotEmpty) {
      sequence.add(eosId);
    }
    return sequence;
  }
}
