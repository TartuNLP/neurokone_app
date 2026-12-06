//
//  OrtModel.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  ONNX Runtime session wrapper replacing the old TfLiteModel. ONNX Runtime is
//  the supported runtime on both iOS and macOS (universal arm64+x86_64), which
//  TensorFlow Lite never was on macOS.

import Foundation
import onnxruntime_objc

class OrtModel {
    // One env per process; creating several is an error in ORT.
    private static let env: ORTEnv? = try? ORTEnv(loggingLevel: .warning)

    let session: ORTSession

    init(modelPath: String) throws {
        guard let env = OrtModel.env else {
            NSLog("QQQ Failed to create the ORT environment")
            throw NSError(domain: "OrtModel", code: 1)
        }
        do {
            let options = try ORTSessionOptions()
            try options.setIntraOpNumThreads(2)
            // The iOS extension lives under a ~120 MB ceiling. The CPU arena
            // keeps every chunk it ever grew to (sized by the longest clause
            // seen), and the memory pattern pre-plans one block per input
            // shape; with both off, activations are freed after each run.
            // Together with the int8 FastSpeech2 this halved the extension's
            // footprint (macOS, one voice: ~82 MB after load, ~110 MB while
            // speaking long text, vs ~168 / ~233 MB before; see CLAUDE.md).
            try options.registerCustomOps(functionPointer: OrtModel.disableArenaAndMemPattern)
            self.session = try ORTSession(env: env, modelPath: modelPath, sessionOptions: options)
            NSLog("QQQ Initialised model \(modelPath)")
        } catch {
            NSLog("QQQ Failed to create the ORT session: \(error.localizedDescription)")
            throw error
        }
    }

    /// `ORTSessionOptions` (objc) has no setters for the CPU memory arena or
    /// the memory pattern, and no session config key covers them. Its
    /// `registerCustomOps(functionPointer:)` is the supported way to reach
    /// the raw `OrtSessionOptions*`: it calls this C function with it, and we
    /// apply the two C API switches instead of registering ops. A non-nil
    /// return is an `OrtStatus*` error, which the wrapper turns into a throw.
    private static let disableArenaAndMemPattern: ORTCAPIRegisterCustomOpsFnPtr = { options, apiBase in
        guard let api = apiBase?.pointee.GetApi(UInt32(ORT_API_VERSION)) else {
            NSLog("QQQ ORT C API version \(ORT_API_VERSION) unavailable; keeping the memory arena")
            return nil
        }
        if let status = api.pointee.DisableCpuMemArena(options) {
            return status
        }
        return api.pointee.DisableMemPattern(options)
    }

    func run(inputs: [String: ORTValue], outputName: String) throws -> Data {
        let outputs = try session.run(withInputs: inputs,
                                      outputNames: [outputName],
                                      runOptions: nil)
        guard let value = outputs[outputName] else {
            throw NSError(domain: "OrtModel", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "missing output '\(outputName)'"])
        }
        return try value.tensorData() as Data
    }

    static func tensor(_ data: Data, _ type: ORTTensorElementDataType, _ shape: [NSNumber]) throws -> ORTValue {
        return try ORTValue(tensorData: NSMutableData(data: data), elementType: type, shape: shape)
    }

    static func tensor(int32s: [Int32], shape: [NSNumber]) throws -> ORTValue {
        return try tensor(int32s.withUnsafeBufferPointer(Data.init), .int32, shape)
    }

    static func tensor(floats: [Float], shape: [NSNumber]) throws -> ORTValue {
        return try tensor(floats.withUnsafeBufferPointer(Data.init), .float, shape)
    }
}
