//
//  VocoderModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  HiFi-GAN v2 (Core ML, fp32): mel[1,160,80] f32 -> audio[1,40960] f32 at
//  22.05 kHz. The input shape is fixed; Synthesizer cuts the mel into
//  160-frame chunks.

import CoreML
import Foundation

final class VocoderModel {
    static let chunkFrames = 160
    static let samplesPerFrame = 256

    private let model: MLModel

    init() throws {
        self.model = try CoreMLModel.load("hifigan-est.v2")
    }

    /// One chunk: exactly chunkFrames x 80 mel values in,
    /// chunkFrames x samplesPerFrame samples out.
    func vocode(_ chunk: ArraySlice<Float>) throws -> [Float] {
        precondition(chunk.count == Self.chunkFrames * FastSpeechModel.melBins, "vocoder chunk size")
        return try autoreleasepool {
            let output = try model.prediction(from: CoreMLModel.features([
                "mel": try CoreMLModel.array(Array(chunk),
                                             shape: [1, Self.chunkFrames, FastSpeechModel.melBins]),
            ]))
            let audio = try CoreMLModel.floats(output, "audio")
            guard audio.count == Self.chunkFrames * Self.samplesPerFrame else {
                throw CoreMLModelError.badOutput("audio")
            }
            return audio
        }
    }
}
