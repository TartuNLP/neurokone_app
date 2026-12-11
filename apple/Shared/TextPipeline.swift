//
//  TextPipeline.swift
//  Shared by the EestiTts speech extensions and the iOS app (in-app voices).
//
//  Text -> sentences -> FastSpeech2 input. With nknorm (NkNorm) text is split
//  into sentences as EstNLTK splits it and every sentence is normalised
//  whole, so numbers and abbreviations agree with their context as they did
//  in the training transcripts, and only then split into clauses when it is
//  too long for one inference (clauseLimit). Without it (library or lexicons
//  failed to load) SentProcessor and the rule-based Preprocessor take over.
//  Mirrors android/app/src/main/java/ee/ut/cs/nlp/neurokone/TextPipeline.java.
//
//  Privacy: never log the text passed through here.

import Foundation

final class TextPipeline {
    /// Clause bound at the normal speaking rate. Memory no longer sets it:
    /// every platform vocodes in 160-frame context windows, so an iPhone SE
    /// extension peaks under 75 MB even for 1000-character sentences and the
    /// Android process at ~+275 MB (2026-12-07). FastSpeech2's positional
    /// tables do: 2048 symbols and 2048 mel frames per call, at up to ~4.7
    /// frames per character, so 400 characters stay under ~1900 frames.
    /// Same bound as android/.../TextPipeline.java.
    static let clauseCharsAtNormalRate = 400

    /// Bound for one clause. durationScale is the model's duration multiplier
    /// (1 / rate for TFLite, 1 / sqrt(speed) in FastSpeechModel.swift): the
    /// frame count grows as speech slows, so the bound shrinks with it.
    static func clauseLimit(durationScale: Double) -> Int {
        let scale = durationScale > 0 ? durationScale : 1
        return max(40, min(1500, Int((Double(clauseCharsAtNormalRate) / scale).rounded())))
    }

    // "{...}" passes its content to the model verbatim, as in Preprocessor.
    private static let curly = /(.*?)\{(.+?)\}(.*)/
    // Single letters and say-as "characters" requests ("a-b-c") keep the
    // Preprocessor's letter names.
    private static let spelledOut = /[a-zõäöüšžA-ZÕÄÖÜŠŽ](-[a-zõäöüšžA-ZÕÄÖÜŠŽ])*/
    // SentProcessor's sentence boundary (without nknorm): . ! or ? not
    // followed by a lower-case word.
    private static let sentenceBoundary = /[.!?]((((\" )| |( \"))(?![a-zäöüõšž]))|(\"?$))/
    // Clause cut points in model text: after , ; or : (the mark stays with
    // the left clause, so the pause survives the cut), else before a
    // conjunction or dash.
    private static let pause = #/[,;:]"? /#
    private static let conjunction = #/ (?=(?:ja|ning|ega|ehk|või|-) )/#
    private static let sentenceEnd = /[.!?]"?$/
    private static let trailingPause = /[\s,;:-]+$/

    private let preprocessor = Preprocessor()

    /// Whether nknorm is in use (false: the rule-based fallback). Loads it.
    var normalising: Bool { NkNorm.shared != nil }

    /// Loads nknorm now (e.g. alongside the models) instead of on first use.
    func warmUp() {
        _ = NkNorm.shared
    }

    /// Sentences of plain text (the in-app path; the speech extensions get
    /// SSML, which SentProcessor.splitSentences cleans up and hands to
    /// sentences(of:)). Every line is a paragraph, as in SentProcessor.
    func split(_ text: String) -> [String] {
        var sentences: [String] = []
        for paragraph in text.split(whereSeparator: \.isNewline) {
            if let split = self.sentences(of: String(paragraph)) {
                sentences += split
                continue
            }
            var rest = Substring(paragraph)
            while let boundary = rest.firstMatch(of: Self.sentenceBoundary) {
                sentences.append(String(rest[...boundary.range.lowerBound]))
                rest = rest[boundary.range.upperBound...]
            }
            if !rest.trimmingCharacters(in: .whitespaces).isEmpty {
                sentences.append(String(rest))
            }
        }
        return sentences
    }

    /// nknorm's sentences of one paragraph, as EstNLTK splits it (no break
    /// after "dr.", initials, ordinals or dates; "{...}" kept whole), or nil
    /// without nknorm or when it rejects the text. A single character stays
    /// whole either way.
    func sentences(of paragraph: String) -> [String]? {
        guard let nk = NkNorm.shared, let split = nk.split(paragraph, flags: NkNorm.keepBraces),
              !split.isEmpty else {
            return nil
        }
        return split
    }

    /// Model-ready text for one sentence, one string per inference.
    func modelInputs(_ sentence: String, durationScale: Double = 1) -> [String] {
        let sentence = sentence.replacingOccurrences(of: "\n", with: "")
        let trimmed = sentence.trimmingCharacters(in: .whitespaces)
        var text: String?
        if let nk = NkNorm.shared, trimmed.count > 1,
           trimmed.wholeMatch(of: Self.spelledOut) == nil {
            text = Self.endSentence(normalise(nk, sentence))
        }
        return Self.clauses(text ?? preprocessor.processSentence(sentence),
                            limit: Self.clauseLimit(durationScale: durationScale))
    }

    /// nil if nknorm rejects any part; "" when there is nothing to say.
    private func normalise(_ nk: NkNorm, _ sentence: String) -> String? {
        var parts: [String] = []
        var rest = Substring(sentence)
        while !rest.isEmpty {
            let match = rest.wholeMatch(of: Self.curly)
            let plain = match.map { String($0.output.1) } ?? String(rest)
            if !plain.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let normalised = nk.normalize(Self.transliterate(plain), flags: NkNorm.modelText) else {
                    return nil
                }
                parts.append(normalised)
            }
            guard let match else { break }
            parts.append(String(match.output.2))
            rest = match.output.3
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // Russian is read with Estonian letters, as the Preprocessor does;
    // tts_preprocess_et (and the model's alphabet) would drop it.
    private static func transliterate(_ text: String) -> String {
        let cyrillic = text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        return cyrillic ? RuProcessor.transcribe(text: text) : text
    }

    // Training sentences end in . ! or ?, as does the Preprocessor's output.
    private static func endSentence(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return text }
        let t = text.replacing(trailingPause, with: "")
        if t.isEmpty { return "" }
        return t.firstMatch(of: sentenceEnd) != nil ? t : t + "."
    }

    /// Splits text longer than limit with as few cuts as possible.
    static func clauses(_ text: String, limit: Int) -> [String] {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        var parts: [String] = []
        while rest.count > limit {
            let cut = lastCut(rest, limit: limit)
            parts.append(rest[..<cut].trimmingCharacters(in: .whitespaces))
            rest = Substring(rest[cut...].trimmingCharacters(in: .whitespaces))
        }
        if !rest.isEmpty {
            parts.append(String(rest))
        }
        return parts
    }

    // Where to end the first clause: the last pause mark that leaves at most
    // limit characters, else the last conjunction, else the last space, each
    // only if the clause keeps at least a third of the limit; failing that
    // the first of them that exists at all, and a hard cut only inside a word
    // longer than the limit.
    private static func lastCut(_ text: Substring, limit: Int) -> String.Index {
        let offset = { (i: String.Index) in text.distance(from: text.startIndex, to: i) }
        let pause = text.matches(of: Self.pause).last { offset($0.range.upperBound) <= limit + 1 }?.range.upperBound
        let conjunction = text.matches(of: Self.conjunction).last { offset($0.range.lowerBound) <= limit }?.range.lowerBound
        let space = text.indices.prefix(limit + 1).last { text[$0] == " " && offset($0) > 0 }
        let candidates = [pause, conjunction, space].compactMap { $0 }
        if let cut = candidates.first(where: { offset($0) >= limit / 3 }) ?? candidates.first {
            return cut
        }
        return text.index(text.startIndex, offsetBy: limit)
    }
}
