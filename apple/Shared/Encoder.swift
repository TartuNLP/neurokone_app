//
//  Encoder.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  The 44-symbol table is the cross-platform contract — keep identical to
//  text_encoder.dart, Encoder.java and tools/models/common.py.

import Foundation

class Encoder {
    private var SYMBOLS: [String] = ["pad", "-"/**/, " ", "!", "\"", "'"/**/, ",", ".", ":"/**/, ";"/**/, "?", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r", "s", "š"/**/, "t", "u", "v", "w", "õ"/**/, "ä"/**/, "ö"/**/, "ü"/**/, "x", "y", "z", /*'ä', 'õ', 'ö', 'ü', 'š', */"ž", "eos"]
    private let padId = 0
    private var loggedUnknownSymbols: Set<String> = []

    func textToIds(text: String) -> [Int] {
        var ids: [Int] = []
        text.forEach { char in
            let symbol = String(char)
            if let id = self.SYMBOLS.firstIndex(of: symbol) {
                ids.append(id)
            } else {
                if self.loggedUnknownSymbols.insert(symbol).inserted {
                    NSLog("QQQ Encoder: unknown symbol, falling back to pad")
                }
                ids.append(self.padId)
            }
        }
        return ids
    }
}
