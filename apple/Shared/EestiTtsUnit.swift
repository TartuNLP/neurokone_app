//
//  EestiTtsUnit.swift
//  Shared by the EestiTts iOS and macOS speech extensions.
//
//  The object that's responsible for rendering the speech the system requests.

import os
import AVFoundation

public class EestiTtsUnit: AVSpeechSynthesisProviderAudioUnit {
    private var request: AVSpeechSynthesisProviderRequest?

    private var outputBus: AUAudioUnitBus
    private var _outputBusses: AUAudioUnitBusArray!

    private var framePosition: AVAudioFramePosition = 0
    private var format: AVAudioFormat

    private var outputMutex = DispatchSemaphore(value: 1)

    private let langCode: String = "et-EE"
    private let voices = ["Mari", "Tambet", "Liivika", "Kalev", "Külli", "Meelis", "Albert", "Indrek", "Vesta", "Peeter"]

    private final let sentprocessor: SentProcessor = SentProcessor()
    // Models are loaded lazily, off the instantiation path — see
    // ensureModelsLoading(). `synthesizer` is only read after modelLoad.wait().
    private let modelLoad = DispatchGroup()
    private let modelLoadLock = NSLock()
    private var modelLoadStarted = false
    private var synthesizer: Synthesizer?
    private var sentIdDone = 0
    private var sentIdRendered = 0
    private var isSynthDone = true
    private var allData: [Data] = []
    private var currentData: Data?
    private var volume: Float = 1.0

    @objc
    override init(componentDescription: AudioComponentDescription,
            options: AudioComponentInstantiationOptions) throws {

        let basicDescription = AudioStreamBasicDescription(
            mSampleRate: 22_050,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        format = AVAudioFormat(
            cmAudioFormatDescription: try! CMAudioFormatDescription(
                audioStreamBasicDescription: basicDescription
            )
        )
        outputBus = try AUAudioUnitBus(format: self.format)
        try super.init(componentDescription: componentDescription, options: options)

        _outputBusses = AUAudioUnitBusArray(
            audioUnit: self,
            busType: AUAudioUnitBusType.output,
            busses: [outputBus]
        )
        // Deliberately NOT loading the models here and NOT calling
        // AVSpeechSynthesisProviderVoice.updateSpeechVoices():
        //
        // - The system instantiates this unit not only to speak but also just
        //   to read `speechVoices` (voice scans), and when we are not the
        //   voice VoiceOver currently speaks with (e.g. Language Detection
        //   hands us a single utterance) the idle extension process may have
        //   been reaped, making that a cold instantiation. Every one of those
        //   paid for two ONNX sessions (~0.5 s on an M-series Mac, a multiple
        //   of that on a phone, ~100 MB) before the instance even existed.
        // - updateSpeechVoices() is the host app's way to say the voice SET
        //   changed; the system answers it with a full rescan that
        //   instantiates this unit again. Calling it from init turned every
        //   instantiation into a voice-list rebuild while the utterance that
        //   caused the instantiation was in flight. The iOS/macOS host apps
        //   call it once at launch instead.
    }

    // MARK: - Public Properties

    public override var speechVoices: [AVSpeechSynthesisProviderVoice] {
        get {
            return self.voices.map { voice in
                // et-EE is the conventional Estonian locale (cf. Apple's own
                // en-US / fi-FI). The macOS Spoken Content agent resolves Speak
                // Selection by the voice's PRIMARY locale, so the voice only
                // serves systems whose Estonian locale is et-EE — i.e. Region =
                // Estonia. On a Mac configured as Estonian-Spain (AppleLocale
                // et_ES) the agent asks for et-ES, matches no Estonian voice,
                // and falls back to English MauiAUSP. Broadening to bare "et"
                // or adding et-ES to supportedLanguages does NOT help (the agent
                // ignores both and just duplicates the UI section), so we keep
                // the correct et-EE and require the system locale to be Estonian.
                return AVSpeechSynthesisProviderVoice(name: voice,
                                                      identifier: "auto.\(langCode.lowercased()).\(voice)",
                                                      primaryLanguages: [langCode],
                                                      supportedLanguages: [langCode])
            }
        }
        set { }
    }

    public override var outputBusses: AUAudioUnitBusArray {
        return _outputBusses
    }

    // 0 inputs, mono output. Without this, auval fails ("Unit Needs to
    // describe its channel handling capabilities") and macOS quarantines the
    // component, so the system never lists the voices.
    public override var channelCapabilities: [NSNumber]? {
        return [0, 1]
    }

    public override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        // The host allocates render resources only when it is about to speak
        // with us (voice scans never get here), so this is the earliest point
        // where loading the models is not wasted work.
        ensureModelsLoading()
    }

    // Starts loading the models exactly once, on a background queue, so
    // neither instantiation nor allocateRenderResources() blocks on it.
    private func ensureModelsLoading() {
        modelLoadLock.lock()
        defer { modelLoadLock.unlock() }
        if modelLoadStarted { return }
        modelLoadStarted = true
        modelLoad.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let started = Date()
            do {
                let loaded = try Synthesizer()
                self.modelLoadLock.lock()
                self.synthesizer = loaded
                self.modelLoadLock.unlock()
                NSLog("QQQ Models loaded in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            } catch {
                NSLog("QQQ Model loading failed: \(error.localizedDescription)")
            }
            self.modelLoad.leave()
        }
    }

    // Blocks until the models are loaded (or their load has failed) and
    // returns the synthesizer, or nil when it is unavailable.
    private func waitForModels() -> Synthesizer? {
        ensureModelsLoading()
        modelLoad.wait()
        modelLoadLock.lock()
        defer { modelLoadLock.unlock() }
        return synthesizer
    }

    private func performRender(
        actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        timestamp: UnsafePointer<AudioTimeStamp>,
        frameCount: AUAudioFrameCount,
        outputBusNumber: Int,
        outputAudioBufferList: UnsafeMutablePointer<AudioBufferList>,
        renderEvents: UnsafePointer<AURenderEvent>?,
        renderPull: AURenderPullInputBlock?
    ) -> AUAudioUnitStatus {
        // The audio buffer to fill with data to return to the system
        let unsafeBuffer = UnsafeMutableAudioBufferListPointer(outputAudioBufferList)[0]
        guard let mData = unsafeBuffer.mData else {
            return kAudioUnitErr_InvalidPropertyValue
        }
        let frames = mData.assumingMemoryBound(to: Float32.self)

        // Clear the target buffer.
        frames.update(repeating: 0, count: Int(frameCount))

        if self.framePosition == 0 {
            // Never busy-wait on the render thread: if no clip is ready yet,
            // return ZERO frames and let the host re-pull. The host drives
            // renders much faster than realtime (offline ~75x), so returning
            // silence here would get recorded into the output — measured 22s
            // of leading silence in AVSpeechSynthesizer.write clips.
            self.outputMutex.wait()
            if self.allData.isEmpty {
                // Guard on an active request: a render pull can arrive before
                // synthesizeSpeechRequest, when isSynthDone still holds its
                // initial true.
                let done = self.isSynthDone && self.request != nil
                self.outputMutex.signal()
                if done {
                    // Nothing queued and synthesis finished: signal completion
                    // or the host keeps pulling until its ~90s cap.
                    actionFlags.pointee = .offlineUnitRenderAction_Complete
                }
                outputAudioBufferList.pointee.mBuffers.mDataByteSize = 0
                return noErr
            }
            NSLog("QQQ Rendering new sentence...")
            self.currentData = self.allData.popLast()
            self.outputMutex.signal()
        }

        guard let audioData = self.currentData else {
            // Handle the case when self.currentData is nil
            return kAudioUnitErr_Uninitialized
        }

        let floatData = audioData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            return ptr.baseAddress?.assumingMemoryBound(to: Float32.self)
        }

        guard let sourceFrames = floatData else {
            // Handle the case when conversion to UnsafeMutablePointer<Float32> fails
            return kAudioUnitErr_InvalidPropertyValue
        }

        // Iterate through the requested number of frames.
        for frame in 0..<frameCount {
            // Copy the source frames into the target buffer.
            frames[Int(frame)] = sourceFrames[Int(self.framePosition)]
            self.framePosition += 1
            // Complete the request if the frame position exceeds the available buffer.
            if self.framePosition >= audioData.count / MemoryLayout<Float32>.size {
                NSLog("QQQ Sentence rendered (length \(self.framePosition)).")
                self.currentData = nil
                self.framePosition = 0
                self.sentIdRendered += 1
                if self.isSynthDone && self.allData.isEmpty {
                    actionFlags.pointee = .offlineUnitRenderAction_Complete
                }
                break
            }
        }

        outputAudioBufferList.pointee.mBuffers.mDataByteSize = UInt32(Int(self.framePosition) * MemoryLayout<Float32>.size)
        return noErr
    }

    public override var internalRenderBlock: AUInternalRenderBlock { self.performRender }

    public override func synthesizeSpeechRequest(_ speechRequest: AVSpeechSynthesisProviderRequest) {
        // Never log request/SSML/sentence content: requests arrive from other apps (privacy).
        NSLog("QQQ Request received (voice: \(speechRequest.voice.name), ssml length: \(speechRequest.ssmlRepresentation.count))")

        let text: String = speechRequest.ssmlRepresentation
        let voice: AVSpeechSynthesisProviderVoice = speechRequest.voice

        guard let synthesizer = waitForModels() else {
            // Models never loaded: finish the request as empty rather than
            // leaving the host pulling silence until its cap.
            NSLog("QQQ Models unavailable, completing request without audio")
            self.outputMutex.wait()
            self.request = speechRequest
            self.allData = []
            self.currentData = nil
            self.framePosition = 0
            self.isSynthDone = true
            self.outputMutex.signal()
            return
        }

        let voiceIndex = voices.firstIndex(of: voice.name) ?? 0
        if voiceIndex == 0 && voice.name != voices[0] {
            NSLog("QQQ Unknown voice '\(voice.name)', falling back to '\(voices[0])'")
        }
        synthesizer.setVoice(voice: voiceIndex)
        self.setProsody(ssml: text, synthesizer: synthesizer)

        var sentences = [] as [String]
        if let match = text.firstMatch(of: /\<say-as interpret-as=\"characters\"\>(.*?)\<\/say-as\>/) {
            sentences = [String(match.output.1.split(separator: "").joined(separator: "-"))]
        }
        else {
            sentences = sentprocessor.splitSentences(speaker: voice.name, input_text: text)
        }
        NSLog("QQQ Split into \(sentences.count) sentences.")

        self.outputMutex.wait()
        self.request = speechRequest
        self.sentIdDone = 0
        self.sentIdRendered = 0
        self.isSynthDone = false
        self.outputMutex.signal()

        // Synthesize BEFORE returning: the host starts pulling renders after
        // this method returns and zero-fills any pull we can't serve — an
        // async pipeline here turned synthesis latency into recorded silence
        // (a 2.5s sentence came back as a 47s clip with 22s of leading
        // silence via AVSpeechSynthesizer.write). This runs on an XPC thread,
        // not the render thread, and synthesis is ~50x faster than realtime.
        for (idx, sentence) in sentences.enumerated() {
            var sentData = synthesizer.synthesizeSentence(sentence: sentence)
            let volumeMul = self.volume
            if volumeMul != 1.0 {
                sentData.withUnsafeMutableBytes { ptr in
                    let floats = ptr.bindMemory(to: Float32.self)
                    for i in 0..<floats.count {
                        floats[i] *= volumeMul
                    }
                }
            }
            self.outputMutex.wait()
            self.allData.insert(sentData, at: 0)
            self.sentIdDone = idx + 1
            self.outputMutex.signal()
            NSLog("QQQ Sentence clip created (length \(sentData.count)).")
        }
        self.outputMutex.wait()
        self.isSynthDone = true
        self.outputMutex.signal()
        NSLog("QQQ Synthesis done.")
    }

    private func setProsody(ssml: String, synthesizer: Synthesizer) {
        if let prosody_text = ssml.firstMatch(of: /\<prosody (.*?)\>/) {
            var text = prosody_text.output.1
            while let match = text.firstMatch(of: /([a-z]+)="(.*?)"/) {
                let current_key = match.output.1
                let current_value = match.output.2
                switch current_key {
                    case "rate":
                        synthesizer.setSpeed(speed: (current_value as NSString).floatValue/100)
                    case "pitch":
                        synthesizer.setPitch(pitch: (current_value as NSString).floatValue/100 + 1)
                    case "volume":
                        switch current_value {
                        case "silent":
                            self.volume = 0
                        case "+0.0dB":
                            self.volume = 1.0
                        default:
                            self.volume = pow(10, (current_value.replacingOccurrences(of: "dB", with: "") as NSString).floatValue/10)
                        }
                    default:
                        break
                }
                text = text[match.range.upperBound...]
            }
        } else {
            synthesizer.setSpeed(speed: 1)
            synthesizer.setPitch(pitch: 1)
            self.volume = 1.0
        }
    }

    public override func cancelSpeechRequest() {
        // Drop everything queued so a cancelled request can't bleed into the
        // next one. An in-flight synthesis Task may still append one stale
        // clip afterwards (same as before); the next request resets state.
        self.outputMutex.wait()
        self.framePosition = 0
        self.currentData = nil
        self.allData = []
        self.isSynthDone = true
        request = nil
        self.outputMutex.signal()
    }
}
