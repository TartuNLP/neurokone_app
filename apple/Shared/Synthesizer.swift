//
//  Synthesizer.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  Text (TextPipeline: nknorm, clause split) -> FastSpeech2 -> HiFi-GAN in
//  160-frame context windows, which bound memory and reproduce vocoding the
//  whole mel at once. Only sentences too long for FastSpeech2's 2048-position
//  window are split into clauses (whose mels are joined).

import AVFoundation

class Synthesizer {
    private var synthMutex = DispatchSemaphore(value: 1)

    private final let textPipeline: TextPipeline = TextPipeline()
    private final let encoder: Encoder = Encoder()

    private let fastSpeech: FastSpeechModel
    private let vocoder: VocoderModel

    // Context frames dropped at each inner window edge (> the vocoder's
    // +-12-frame receptive field).
    private let contextFrames = 16

    init() throws {
        self.fastSpeech = try FastSpeechModel()
        self.vocoder = try VocoderModel()
        // nknorm's lexicons load here too, off the request path.
        self.textPipeline.warmUp()
    }

    /// nknorm's sentences of one paragraph (EstNLTK's segmentation), or nil
    /// without nknorm; see TextPipeline.sentences(of:). Thread-safe without
    /// the synthesis lock: nknorm serialises its own calls.
    func sentences(of paragraph: String) -> [String]? {
        self.textPipeline.sentences(of: paragraph)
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

        // FastSpeechModel scales durations by 1 / sqrt(speed).
        let durationScale = settings.speed > 0 ? 1 / Double(settings.speed).squareRoot() : 1
        let clauses: [String] = self.textPipeline.modelInputs(sentence, durationScale: durationScale)
        NSLog("QQQ Sentence split into \(clauses.count) clause(s).")
        if clauses.isEmpty {
            return Data()
        }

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

    // The vocoder takes fixed 160-frame windows that overlap by 2 x 16
    // frames. Each window keeps only the frames at least 16 frames from its
    // inner edges (the first window starts at frame 0, the last ends at the
    // mel's end), so every kept frame has the context it has in one-shot
    // vocoding — HiFi-GAN's receptive field is +-12 frames — and the audio
    // equals vocoding the whole mel at once. Only a mel shorter than one
    // window is padded (with its last frame), and that padding's audio is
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

        var audio: [Float] = []
        audio.reserveCapacity(frames * hop)
        var kept = 0
        while kept < frames {
            let start = min(max(kept - contextFrames, 0), frames - chunk)
            let end = start + chunk
            let keepEnd = end == frames ? end : end - contextFrames
            let window = try vocoder.vocode(mel[(start * bins)..<(end * bins)])
            audio.append(contentsOf: window[((kept - start) * hop)..<((keepEnd - start) * hop)])
            kept = keepEnd
        }
        return audio
    }
}
