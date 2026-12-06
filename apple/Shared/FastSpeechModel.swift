//
//  FastSpeechModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  FastSpeech2 (ONNX): input_ids[1,N] i32, speaker_ids[1] i32,
//  speed/f0/energy_ratios[1] f32 -> mel[1,T,80] f32.
//  I/O names are canonicalized by tools/models/02_export.py.

import Foundation
import onnxruntime_objc

// Per-request FastSpeech2 controls. They travel with every call instead of
// living on the model: one model set serves every AU instance (one per voice)
// in the extension process, so nothing request-specific may be stored on it.
struct SpeechSettings {
    var voice: Int = 0      // speaker_ids: index into the fixed 10-voice table
    var speed: Float = 1.0  // speaking-rate multiplier, 0.1 - 6
    var pitch: Float = 1.0  // 0.25 - 4
    var energy: Float = 1.0
}

class FastSpeechModel: OrtModel {
    func getMelSpectrogram(inputIds: [Int], settings: SpeechSettings) throws -> Data {
        //speed input is actually the audio length multiplier so the faster the speech, the lower value the input
        let speedRatio = 1.0 / sqrt(settings.speed)
        let inputs: [String: ORTValue] = [
            "input_ids": try OrtModel.tensor(int32s: inputIds.map { Int32($0) },
                                             shape: [1, NSNumber(value: inputIds.count)]),
            "speaker_ids": try OrtModel.tensor(int32s: [Int32(settings.voice)], shape: [1]),
            "speed_ratios": try OrtModel.tensor(floats: [speedRatio], shape: [1]),
            "f0_ratios": try OrtModel.tensor(floats: [settings.pitch], shape: [1]),
            "energy_ratios": try OrtModel.tensor(floats: [settings.energy], shape: [1]),
        ]
        return try run(inputs: inputs, outputName: "mel")
    }
}
