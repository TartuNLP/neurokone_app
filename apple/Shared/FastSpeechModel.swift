//
//  FastSpeechModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  FastSpeech2 as two Core ML models (tools/models/06_coreml.py), with the
//  length regulator between them done here, because its output length
//  depends on the data:
//
//    encoder: input_ids[1,N] i32, speaker_ids[1] i32, f0_ratios[1] f32,
//             energy_ratios[1] f32, f0_dropout_mask[1,N,256] f32,
//             energy_dropout_mask[1,N,256] f32
//          -> hidden[1,N,256] f32, durations[1,N] f32
//    here:    frames_i = round_half_even(durations_i / sqrt(speed));
//             hidden_i repeated frames_i times
//    decoder: hidden[1,T,256] f32, speaker_ids[1] i32 -> mel[1,T,80] f32
//
//  tools/models/common.py (length_regulate, dropout_masks) mirrors this file;
//  keep the two in step.

import CoreML
import Foundation

// Per-request FastSpeech2 controls. They travel with every call instead of
// living on the model: one model set serves every AU instance (one per voice)
// in the extension process, so nothing request-specific may be stored on it.
struct SpeechSettings {
    var voice: Int = 0      // speaker_ids: index into the fixed 10-voice table
    var speed: Float = 1.0  // speaking-rate multiplier, 0.1 - 6
    var pitch: Float = 1.0  // 0.25 - 4
    var energy: Float = 1.0
}

final class FastSpeechModel {
    static let hiddenSize = 256
    static let melBins = 80
    // The positional tables have 2048 entries: bounds symbols and frames per call.
    static let maxPositions = 2048

    private let encoder: MLModel
    private let decoder: MLModel
    private var random = SystemRandomNumberGenerator()

    init() throws {
        self.encoder = try CoreMLModel.load("fastspeech2-est.encoder")
        self.decoder = try CoreMLModel.load("fastspeech2-est.decoder")
    }

    /// Mel frames for one clause, row-major [frames][80]. Not thread-safe:
    /// Synthesizer serializes the calls.
    func getMelSpectrogram(inputIds: [Int], settings: SpeechSettings) throws -> [Float] {
        var mel: [Float] = []
        // Longer input than the positional table can't run in one call (the
        // clause splitter keeps real text far below this).
        var start = 0
        while start < inputIds.count {
            let end = min(start + Self.maxPositions, inputIds.count)
            mel += try melSpectrogram(Array(inputIds[start..<end]), settings)
            start = end
        }
        return mel
    }

    private func melSpectrogram(_ ids: [Int], _ settings: SpeechSettings) throws -> [Float] {
        let symbols = ids.count
        let width = Self.hiddenSize
        let (hidden, durations) = try autoreleasepool { () -> ([Float], [Float]) in
            let output = try encoder.prediction(from: CoreMLModel.features([
                "input_ids": try CoreMLModel.array(ids.map { Int32($0) }, shape: [1, symbols]),
                "speaker_ids": try CoreMLModel.array([Int32(settings.voice)], shape: [1]),
                "f0_ratios": try CoreMLModel.array([settings.pitch], shape: [1]),
                "energy_ratios": try CoreMLModel.array([settings.energy], shape: [1]),
                // The original model keeps Dropout(0.5) on at inference on
                // these two embeddings; that noise is the prosody texture
                // (without it the voices sound monotone). Fresh draw per call.
                "f0_dropout_mask": try CoreMLModel.array(dropoutMask(symbols * width),
                                                         shape: [1, symbols, width]),
                "energy_dropout_mask": try CoreMLModel.array(dropoutMask(symbols * width),
                                                             shape: [1, symbols, width]),
            ]))
            return (try CoreMLModel.floats(output, "hidden"), try CoreMLModel.floats(output, "durations"))
        }
        guard hidden.count == symbols * width, durations.count == symbols else {
            throw CoreMLModelError.badOutput("hidden/durations")
        }

        // The model's duration_outputs * speed_ratios, rounded half to even
        // like tf.round. The speed input is a rate, so its ratio is inverted.
        let speedRatio: Float = 1.0 / settings.speed.squareRoot()
        let frames = durations.map { duration -> Int in
            let scaled = (duration * speedRatio).rounded(.toNearestOrEven)
            return scaled.isFinite ? Int(min(max(scaled, 0), Float(Self.maxPositions))) : 0
        }

        // Repeat each symbol's hidden state by its frame count and decode.
        // A clause can't exceed the positional table in one decoder call;
        // past it (only at very slow rates), decode in symbol-aligned parts.
        var mel: [Float] = []
        var regulated: [Float] = []
        var regulatedFrames = 0
        for (symbol, count) in frames.enumerated() where count > 0 {
            if regulatedFrames + count > Self.maxPositions {
                mel += try decode(regulated, frames: regulatedFrames, voice: settings.voice)
                regulated.removeAll(keepingCapacity: true)
                regulatedFrames = 0
            }
            let row = hidden[(symbol * width)..<((symbol + 1) * width)]
            for _ in 0..<count {
                regulated.append(contentsOf: row)
            }
            regulatedFrames += count
        }
        if regulatedFrames > 0 {
            mel += try decode(regulated, frames: regulatedFrames, voice: settings.voice)
        }
        return mel
    }

    private func decode(_ regulated: [Float], frames: Int, voice: Int) throws -> [Float] {
        return try autoreleasepool {
            let output = try decoder.prediction(from: CoreMLModel.features([
                "hidden": try CoreMLModel.array(regulated, shape: [1, frames, Self.hiddenSize]),
                "speaker_ids": try CoreMLModel.array([Int32(voice)], shape: [1]),
            ]))
            let mel = try CoreMLModel.floats(output, "mel")
            guard mel.count == frames * Self.melBins else { throw CoreMLModelError.badOutput("mel") }
            return mel
        }
    }

    /// TF's Dropout(0.5) at inference: each element kept with p = 1/2 and
    /// scaled by 1/(1 - 0.5), i.e. 0 or 2.
    private func dropoutMask(_ count: Int) -> [Float] {
        var mask = [Float](repeating: 0, count: count)
        var bits: UInt64 = 0
        for i in 0..<count {
            if i & 63 == 0 {
                bits = random.next()
            }
            mask[i] = (bits & 1) == 1 ? 2 : 0
            bits >>= 1
        }
        return mask
    }
}
