//
//  CoreMLModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  Core ML helpers for the models in apple/Models/ (Xcode compiles each
//  .mlpackage into an .mlmodelc inside the extension). Core ML is part of the
//  OS on both platforms, so the extensions link no third-party ML runtime.
//  The models come from tools/models/06_coreml.py.

import CoreML
import Foundation

enum CoreMLModelError: Error, CustomStringConvertible {
    case missing(String)
    case badOutput(String)

    var description: String {
        switch self {
        case .missing(let name): return "model \(name).mlmodelc is not in the bundle"
        case .badOutput(let name): return "model output '\(name)' is missing or malformed"
        }
    }
}

enum CoreMLModel {
    /// Loads `<name>.mlmodelc` from the extension bundle, for the CPU.
    ///
    /// CPU only, on purpose (measured in tools/models/05_parity.py):
    /// the FastSpeech2 halves take variable-length input, which the Neural
    /// Engine can't run and which the GPU recompiles for every new length;
    /// the vocoder must stay fp32 (fp16 is audible on it), and the Neural
    /// Engine computes in fp16 only. The CPU runs the whole pipeline at about
    /// 1/100 of real time on an M-series Mac. iOS also refuses GPU work from
    /// processes in the background, which a speech extension usually is.
    static func load(_ name: String) throws -> MLModel {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else {
            throw CoreMLModelError.missing(name)
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        return try MLModel(contentsOf: url, configuration: configuration)
    }

    static func array(_ values: [Float], shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float32)
        array.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
            // A freshly allocated MLMultiArray is dense and row-major.
            _ = buffer.update(fromContentsOf: values)
        }
        return array
    }

    static func array(_ values: [Int32], shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .int32)
        array.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, _ in
            _ = buffer.update(fromContentsOf: values)
        }
        return array
    }

    static func features(_ values: [String: MLMultiArray]) throws -> MLFeatureProvider {
        return try MLDictionaryFeatureProvider(
            dictionary: values.mapValues { MLFeatureValue(multiArray: $0) })
    }

    /// A float output as a dense row-major array. Core ML may hand back
    /// outputs with padded strides; MLShapedArray copies them out correctly.
    static func floats(_ output: MLFeatureProvider, _ name: String) throws -> [Float] {
        guard let array = output.featureValue(for: name)?.multiArrayValue,
              array.dataType == .float32 else {
            throw CoreMLModelError.badOutput(name)
        }
        return MLShapedArray<Float>(array).scalars
    }
}
