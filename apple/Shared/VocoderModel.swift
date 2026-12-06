//
//  VocoderModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  HiFi-GAN (ONNX): mel[1,T,80] f32 -> audio[1,S,1] f32 @ 22.05 kHz.

import Foundation

class VocoderModel: OrtModel {
    private let bytesInFrame = 4 * 80

    func getAudio(input: Data) throws -> Data {
        let frames = input.count / bytesInFrame
        let mel = try OrtModel.tensor(input, .float, [1, NSNumber(value: frames), 80])
        return try run(inputs: ["mel": mel], outputName: "audio")
    }
}
