//
//  Encoder.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  The 44-symbol table is the cross-platform contract — keep identical to
//  text_encoder.dart, Encoder.java and tools/models/common.py.

import Foundation

class Encoder {
    private var SYMBOLS: [String] = ["pad", "-"/**/, " ", "!", "\"", "'"/**/, ",", ".", ":"/**/, ";"/**/, "?", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r", "s", "š"/**/, "t", "u", "v", "w", "õ"/**/, "ä"/**/, "ö"/**/, "ü"/**/, "x", "y", "z", /*'ä', 'õ', 'ö', 'ü', 'š', */"ž", "eos"]
    private lazy var eosId: Int = self.SYMBOLS.firstIndex(of: "eos")!

    // As in training (TensorFlowTTS EstProcessor.text_to_sequence): symbols
    // outside the table are dropped, and the sequence ends with eos (it had a
    // 0-frame duration; without it the model treats the last real symbol as
    // the end and clips it). Same in text_encoder.dart and Encoder.java.
    func textToIds(text: String) -> [Int] {
        var ids: [Int] = []
        var unknown = 0
        text.forEach { char in
            if let id = self.SYMBOLS.firstIndex(of: String(char)) {
                ids.append(id)
            } else {
                unknown += 1
            }
        }
        // Never log the text itself (privacy), only how much was dropped.
        if unknown > 0 {
            NSLog("QQQ Encoder: dropped \(unknown) unknown symbol(s)")
        }
        if !ids.isEmpty {
            ids.append(self.eosId)
        }
        return ids
    }
}
