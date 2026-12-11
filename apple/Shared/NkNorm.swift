//
//  NkNorm.swift
//  Shared by the EestiTts speech extensions and the iOS app.
//
//  Estonian text normalisation from nknorm (native/): a C++ port of TartuNLP's
//  tts_preprocess_et on the Vabamorf morphology engine — the preprocessing the
//  FastSpeech2 training transcripts went through. Numbers, dates, units and
//  abbreviations become words that agree with their context
//  ("5 sõbraga" -> "viie sõbraga").
//
//  Privacy: never log the text passed through here.

import Foundation
import NkNormC

final class NkNorm: @unchecked Sendable {
    /// Spell out ?! and mark capitals (tts_preprocess_et's accessibility option).
    static let accessibility: UInt32 = 1
    /// Also apply the training-data text steps: the result is ready for the Encoder.
    static let modelText: UInt32 = 2
    /// split(): never end a sentence inside "{...}" (text passed to the model verbatim).
    static let keepBraces: UInt32 = 4

    /// The process-wide normaliser (Vabamorf has process-global state), loaded
    /// on first use (~150 ms, ~20 MB), or nil when it can't be loaded; callers
    /// then fall back to the rule-based Preprocessor. Thread-safe: the library
    /// serialises calls internally.
    static let shared: NkNorm? = load()

    private let handle: OpaquePointer

    private init(handle: OpaquePointer) {
        self.handle = handle
    }

    private static func load() -> NkNorm? {
        guard let lexicon = lexiconURL("et"), let disambiguator = lexiconURL("et3") else {
            NSLog("QQQ nknorm lexicons not found, using the rule-based preprocessor")
            return nil
        }
        let started = Date()
        var err = [CChar](repeating: 0, count: 256)
        guard let handle = nk_open(lexicon.path, disambiguator.path, &err, err.count) else {
            NSLog("QQQ nknorm unavailable (\(message(err))), using the rule-based preprocessor")
            return nil
        }
        NSLog("QQQ nknorm \(String(cString: nk_version())) loaded in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return NkNorm(handle: handle)
    }

    // A speech extension bundles the lexicons itself; the iOS app reads the
    // copy in its embedded extension instead of shipping a second one.
    private static func lexiconURL(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "dct") {
            return url
        }
        guard let plugIns = Bundle.main.builtInPlugInsURL,
              let appexes = try? FileManager.default.contentsOfDirectory(
                at: plugIns, includingPropertiesForKeys: nil) else {
            return nil
        }
        for appex in appexes where appex.pathExtension == "appex" {
            if let url = Bundle(url: appex)?.url(forResource: name, withExtension: "dct") {
                return url
            }
        }
        return nil
    }

    private static func message(_ err: [CChar]) -> String {
        err.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    /// Normalises one sentence; nil when the library rejects it (it fails
    /// exactly where the Python reference raises) so the caller can fall back.
    func normalize(_ sentence: String, flags: UInt32) -> String? {
        var err = [CChar](repeating: 0, count: 256)
        guard let out = nk_normalize(handle, sentence, flags, &err, err.count) else {
            // The library's messages never contain the input text.
            NSLog("QQQ nknorm could not normalise a sentence: \(Self.message(err))")
            return nil
        }
        defer { nk_free(out) }
        return String(cString: out)
    }

    /// Splits text into sentences as EstNLTK does (the segmentation the
    /// training transcripts were normalised in): no break after "dr.", "nt.",
    /// initials, ordinals or dates. The sentences cover the whole text,
    /// without surrounding whitespace. nil when the library rejects the text
    /// (where EstNLTK raises), so the caller can fall back.
    func split(_ text: String, flags: UInt32) -> [String]? {
        var err = [CChar](repeating: 0, count: 256)
        var count = 0
        guard let out = nk_split(handle, text, flags, &count, &err, err.count) else {
            // The library's messages never contain the input text.
            NSLog("QQQ nknorm could not split a text: \(Self.message(err))")
            return nil
        }
        defer { nk_free(out) }
        var sentences: [String] = []
        var p = UnsafePointer(out)
        for _ in 0..<count {
            sentences.append(String(cString: p))
            p += strlen(p) + 1
        }
        return sentences
    }
}
