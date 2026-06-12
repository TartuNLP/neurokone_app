//
//  FastSpeechModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  FastSpeech2 (ONNX): input_ids[1,N] i32, speaker_ids[1] i32,
//  speed/f0/energy_ratios[1] f32 -> mel[1,T,80] f32.
//  I/O names are canonicalized by tools/models/02_export.py.

import Foundation
import onnxruntime_objc

class FastSpeechModel: OrtModel {
    private var voice: Int = 0
    private var speed: Float = 1.0  //0.1 - 6
    private var pitch: Float = 1.0  //0.25 - 4
    private var energy: Float = 1.0

    func setVoice(voice: Int) {
        self.voice = voice
    }

    func setSpeed(speed: Float) {
        self.speed = 1.0 / sqrt(speed)  //speed input is actually the audio length multiplier so the faster the speech, the lower value the input
    }

    func setPitch(pitch: Float) { self.pitch = pitch }

    func setEnergy(energy: Float) { self.energy = energy }

    func getMelSpectrogram(inputIds: [Int]) throws -> Data {
        let inputs: [String: ORTValue] = [
            "input_ids": try OrtModel.tensor(int32s: inputIds.map { Int32($0) },
                                             shape: [1, NSNumber(value: inputIds.count)]),
            "speaker_ids": try OrtModel.tensor(int32s: [Int32(self.voice)], shape: [1]),
            "speed_ratios": try OrtModel.tensor(floats: [self.speed], shape: [1]),
            "f0_ratios": try OrtModel.tensor(floats: [self.pitch], shape: [1]),
            "energy_ratios": try OrtModel.tensor(floats: [self.energy], shape: [1]),
        ]
        return try run(inputs: inputs, outputName: "mel")
    }
}
