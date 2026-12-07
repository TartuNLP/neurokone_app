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

    private var synthesizer: FastSpeechModel!
    private var vocoder: VocoderModel!

    private let bytesInFrame = 4*80 //80 bins of 4-byte float values
    private let audioChunkSize = 160
    private let overlapSize = 16
    private let maxClauseChars = 120 //bound FastSpeech2 input length so peak attention memory stays bounded

    init() throws {
        self.synthesizer = try FastSpeechModel(modelPath: Bundle.main.path(forResource: "fastspeech2-est.int8", ofType: "onnx")!)
        self.vocoder = try VocoderModel(modelPath: Bundle.main.path(forResource: "hifigan-est.v2", ofType: "onnx")!)
    }

    // Thread-safe: one Synthesizer serves every AU instance in the extension
    // process (see EestiTtsUnit's SharedModels), so calls from different
    // voices' instances run one sentence at a time. That also keeps at most
    // one inference's activations in memory. Text processing is inside the
    // lock too: Encoder keeps mutable state.
    func synthesizeSentence(sentence: String, settings: SpeechSettings) -> Data {
        self.synthMutex.wait()
        defer { self.synthMutex.signal() }

        let processedSentence = preprocessor.processSentence(sentence.replacingOccurrences(of: "\n", with: ""))
        let clauses: [String] = processedSentence.count > self.maxClauseChars
            ? self.sentProcessor.splitSentence(sent: processedSentence)
            : [processedSentence]
        NSLog("QQQ Sentence split into \(clauses.count) clause(s).")

        var output = Data()
        do {
            var synthOutput = Data()
            for clause in clauses {
                let ids: [Int] = encoder.textToIds(text: clause)
                synthOutput += try self.synthesizer.getMelSpectrogram(inputIds: ids, settings: settings)
            }

            for id in 0...synthOutput.count/(bytesInFrame*(self.audioChunkSize - self.overlapSize)) {

                var start_id = id*bytesInFrame*(self.audioChunkSize - self.overlapSize)
                let end_id = min(synthOutput.count, bytesInFrame*((id+1)*self.audioChunkSize - id*self.overlapSize))

                var padding = Data()
                var tempOverlapAddition = 0
                let length = (end_id-start_id)/bytesInFrame
                if length % 2 != 0 {
                    if start_id == 0 {
                        padding = Data(repeating: 0, count: bytesInFrame)
                    } else {
                        start_id -= bytesInFrame
                        tempOverlapAddition = 1
                    }
                }
                let vocInput = synthOutput.subdata(in: start_id..<end_id) + padding
                let vocOutput = try self.vocoder.getAudio(input: vocInput)

                let tempOverlapSize = self.overlapSize + tempOverlapAddition
                let overlapRatio: Double = Double(bytesInFrame * tempOverlapSize) / Double(end_id - start_id)
                if id != 0 && end_id == synthOutput.count && overlapRatio >= 1 {
                    break
                }
                let numValuesCut = Int(ceil(Double(vocOutput.count)*overlapRatio/2.0))
                let fullOverlapBytes = 2 * numValuesCut

                if id == 0 {
                    output += vocOutput
                } else {
                    // Crossfade the overlap region instead of hard-splicing it:
                    // a linear ramp between the previous chunk's tail and this
                    // chunk's head removes audible seams.
                    let crossfadeBytes = min(fullOverlapBytes, output.count, vocOutput.count)
                    if crossfadeBytes > 0 {
                        var blended = Data(count: crossfadeBytes)
                        let prevStartByte = output.count - crossfadeBytes
                        blended.withUnsafeMutableBytes { outPtr in
                            output.withUnsafeBytes { prevPtr in
                                vocOutput.withUnsafeBytes { nextPtr in
                                    let outFloats = outPtr.bindMemory(to: Float32.self)
                                    let prevFloats = prevPtr.bindMemory(to: Float32.self)
                                    let nextFloats = nextPtr.bindMemory(to: Float32.self)
                                    let nSamples = crossfadeBytes / 4
                                    let prevSampleStart = prevStartByte / 4
                                    for i in 0..<nSamples {
                                        let ramp = nSamples > 1 ? Float32(i) / Float32(nSamples - 1) : 1.0
                                        outFloats[i] = prevFloats[prevSampleStart + i] * (1 - ramp) + nextFloats[i] * ramp
                                    }
                                }
                            }
                        }
                        output.removeLast(crossfadeBytes)
                        output += blended
                        if crossfadeBytes < vocOutput.count {
                            output += vocOutput.subdata(in: crossfadeBytes..<vocOutput.count)
                        }
                    } else {
                        output += vocOutput
                    }
                }
                if end_id == synthOutput.count {
                    break
                }
            }
        } catch {
            NSLog("QQQ Synthesis failed: \(error.localizedDescription)")
        }
        return output
    }
}
