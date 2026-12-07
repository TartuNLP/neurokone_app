//
//  Synthesizer.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  FastSpeech2 -> chunked HiFi-GAN vocoding with crossfaded overlaps. Long
//  sentences are split into clauses first: FastSpeech2's attention memory
//  grows quadratically with input length, and speech extensions run under a
//  tight memory ceiling.

import AVFoundation

class Synthesizer {
    private var synthMutex = DispatchSemaphore(value: 1)

    private final let preprocessor: Preprocessor = Preprocessor()
    private final let encoder: Encoder = Encoder()
    private final let sentProcessor: SentProcessor = SentProcessor()

    private let fastSpeech: FastSpeechModel
    private let vocoder: VocoderModel

    private let overlapFrames = 16
    private let maxClauseChars = 120 //bound FastSpeech2 input length so peak attention memory stays bounded

    init() throws {
        self.fastSpeech = try FastSpeechModel()
        self.vocoder = try VocoderModel()
    }

    // Thread-safe: one Synthesizer serves every AU instance in the extension
    // process (see EestiTtsUnit's SharedModels), so calls from different
    // voices' instances run one sentence at a time. That also keeps at most
    // one inference's activations in memory. Text processing is inside the
    // lock too: Encoder keeps mutable state.
    // Returns 22.05 kHz mono float32 samples.
    func synthesizeSentence(sentence: String, settings: SpeechSettings) -> Data {
        self.synthMutex.wait()
        defer { self.synthMutex.signal() }

        let processedSentence = preprocessor.processSentence(sentence.replacingOccurrences(of: "\n", with: ""))
        let clauses: [String] = processedSentence.count > self.maxClauseChars
            ? self.sentProcessor.splitSentence(sent: processedSentence)
            : [processedSentence]
        NSLog("QQQ Sentence split into \(clauses.count) clause(s).")

        do {
            var mel: [Float] = []
            for clause in clauses {
                let ids: [Int] = encoder.textToIds(text: clause)
                mel += try self.fastSpeech.getMelSpectrogram(inputIds: ids, settings: settings)
            }
            let audio = try self.vocode(mel)
            return audio.withUnsafeBufferPointer { Data(buffer: $0) }
        } catch {
            NSLog("QQQ Synthesis failed: \(error)")
            return Data()
        }
    }

    // The vocoder takes fixed 160-frame chunks. They start every 144 frames;
    // the last one is aligned to the end of the mel instead of being padded,
    // and each overlap is crossfaded linearly. Only a mel shorter than one
    // chunk is padded (with its last frame), and that padding's audio is
    // dropped. tools/models/common.py vocode_chunked mirrors this, and
    // 05_parity.py gates it against vocoding the whole mel at once.
    private func vocode(_ mel: [Float]) throws -> [Float] {
        let bins = FastSpeechModel.melBins
        let chunk = VocoderModel.chunkFrames
        let hop = VocoderModel.samplesPerFrame
        let frames = mel.count / bins
        if frames == 0 {
            return []
        }
        if frames <= chunk {
            var padded = mel
            padded.reserveCapacity(chunk * bins)
            let lastFrame = mel[((frames - 1) * bins)..<(frames * bins)]
            for _ in frames..<chunk {
                padded.append(contentsOf: lastFrame)
            }
            return Array(try vocoder.vocode(padded[...]).prefix(frames * hop))
        }

        var starts = Array(stride(from: 0, to: frames - chunk, by: chunk - overlapFrames))
        starts.append(frames - chunk)
        var audio = try vocoder.vocode(mel[0..<(chunk * bins)])
        audio.reserveCapacity(frames * hop)
        var previousEnd = chunk
        for start in starts.dropFirst() {
            let next = try vocoder.vocode(mel[(start * bins)..<((start + chunk) * bins)])
            let overlap = (previousEnd - start) * hop
            let base = audio.count - overlap
            let denominator = Float(max(overlap - 1, 1))
            for i in 0..<overlap {
                let ramp = Float(i) / denominator
                audio[base + i] = audio[base + i] * (1 - ramp) + next[i] * ramp
            }
            audio.append(contentsOf: next[overlap...])
            previousEnd = start + chunk
        }
        return audio
    }
}
