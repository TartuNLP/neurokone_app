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
            // The extension runs under a tight memory ceiling; a second thread
            // buys little for these graphs but costs arena memory.
            try options.setIntraOpNumThreads(2)
            self.session = try ORTSession(env: env, modelPath: modelPath, sessionOptions: options)
            NSLog("QQQ Initialised model \(modelPath)")
        } catch {
            NSLog("QQQ Failed to create the ORT session: \(error.localizedDescription)")
            throw error
        }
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
