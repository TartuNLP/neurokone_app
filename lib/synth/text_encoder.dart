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

  // As in training (TensorFlowTTS EstProcessor.text_to_sequence): symbols
  // outside the table are dropped, and the sequence ends with eos (it had a
  // 0-frame duration; without it the model treats the last real symbol as
  // the end and clips it). Same in Encoder.java and Encoder.swift.
  List<int> textToIds(String symbols) {
    List<int> sequence = [];
    int unknown = 0;
    for (String symbol in symbols.characters) {
      int? id = SYMBOL_TO_ID[symbol];
      if (id == null) {
        unknown++;
      } else {
        sequence.add(id);
      }
    }
    // Never log the text itself (privacy), only how much was dropped.
    if (unknown > 0) {
      logger.d('textToIds: dropped $unknown unknown symbol(s)');
    }
    if (sequence.isNotEmpty) {
      sequence.add(eosId);
    }
    return sequence;
  }
}
