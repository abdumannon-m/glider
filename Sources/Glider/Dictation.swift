import AVFoundation
import Speech
import GliderCore

enum SpeechLanguage: String, CaseIterable {
    case english = "English"
    case russian = "Russian"
    case auto = "Auto (All)"
}

/// On-device (or multilingual auto-detect) speech recognition with explicit or adaptive silence-based finish.
@MainActor final class Dictation {
    private let engine = AVAudioEngine()
    private var recognition: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var id = UUID()
    private var tapping = false
    private var cloudMode = false
    private var cloudKey: String?
    private var cloudSamples: [Int16] = []
    private var cloudSampleRate = 16_000
    private var endpoint = SpeechEndpoint()
    private var hasWords = false
    private var latestText = ""
    private var latestNormText = ""
    private var lastTextChangedAt: TimeInterval = 0
    private var lastWordsChangedAt: TimeInterval = 0
    private var deadline:Task<Void,Never>?
    private var fastCommitTask: Task<Void, Never>?
    private var resultCallback: ((String?, Bool) -> Void)?
    private(set) var endTime: TimeInterval?
    private var notifyTimeout: (() -> Void)?
    private var notifiedSpeechEnd = false
    private var silentSeconds = 0.0
    private var sawNonZeroAudio = false
    private var warnedZeroAudio = false
    var onAudioStart: ((Int) -> Void)?
    var onAudioBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onAudioLevel: ((Float) -> Void)?
    var onZeroAudio: (() -> Void)?
    var onSpeechEnd: ((String, TimeInterval, Double, Double) -> Void)?
    /// A short pause in the middle of listening, with the words heard so far. The microphone stays on.
    var onPause: ((String) -> Void)?
    private var pausedText = ""
    func stop() {
        id = UUID()
        notifyTimeout = nil
        resultCallback = nil
        deadline?.cancel()
        deadline = nil
        fastCommitTask?.cancel()
        fastCommitTask = nil
        onAudioStart = nil
        onAudioBuffer = nil
        onAudioLevel = nil
        onZeroAudio = nil
        onSpeechEnd = nil
        onPause = nil
        finish(notify: false)
        recognition?.cancel()
        recognition = nil
        request = nil
        cloudMode = false
        cloudKey = nil
        cloudSamples.removeAll(keepingCapacity: false)
        engine.reset()
    }
    func finish(trigger: String = "manual_finish", adjustedEnd: TimeInterval? = nil, notify: Bool = true) {
        if tapping {
            let endedAt = adjustedEnd ?? ProcessInfo.processInfo.systemUptime
            endTime = endedAt
            if notify && !notifiedSpeechEnd {
                notifiedSpeechEnd = true
                onSpeechEnd?(trigger, endedAt, endpoint.voiced, endpoint.quiet)
            }
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            tapping = false
            if cloudMode {
                let pcm = cloudSamples
                let sr = cloudSampleRate
                let key = cloudKey
                let cb = resultCallback
                let token = id
                cloudSamples.removeAll(keepingCapacity: false)
                if notify, let key, let cb, pcm.count > sr / 5 {
                    let wav = Self.encodeWav(samples: pcm, sampleRate: sr)
                    Task { [weak self] in
                        let transcript = try? await Router.transcribe(
                            key: key, wavData: wav,
                            promptHint: "Glider, Antigravity, Telegram, Claude, Safari, Chrome, YouTube, Gmail, OpenAI, WhatsApp, split screen")
                        await MainActor.run {
                            guard let self, self.id == token else { return }
                            self.stop()
                            cb(transcript, true)
                        }
                    }
                } else if notify, let cb {
                    self.stop()
                    cb(nil, true)
                }
                return
            }
            if notify && trigger == "auto_pause" {
                let token = id
                fastCommitTask?.cancel()
                let settledAlready = (ProcessInfo.processInfo.systemUptime - self.lastTextChangedAt) >= 0.22
                let initialWaitMs = settledAlready ? 45 : 140
                fastCommitTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(initialWaitMs))
                    guard !Task.isCancelled, let self, self.id == token else { return }
                    let sinceChange = ProcessInfo.processInfo.systemUptime - self.lastTextChangedAt
                    if sinceChange < 0.12 {
                        try? await Task.sleep(for: .milliseconds(110))
                        guard !Task.isCancelled, self.id == token else { return }
                    }
                    let committed = self.latestText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !committed.isEmpty, let cb = self.resultCallback else { return }
                    self.stop()
                    cb(committed, true)
                }
            }
            if let notifyTimeout {
                let token = id
                deadline = Task { [weak self] in
                    try? await Task.sleep(for:.seconds(4))
                    guard !Task.isCancelled,let self,self.id == token else {return}
                    self.stop()
                    notifyTimeout()
                }
            }
        }
        request?.endAudio()
    }
    private static func encodeWav(samples: [Int16], sampleRate: Int) -> Data {
        let byteCount = samples.count * 2
        var data = Data(capacity: 44 + byteCount)
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        data.append(Data("RIFF".utf8))
        appendLE(UInt32(36 + byteCount))
        data.append(Data("WAVEfmt ".utf8))
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(1))
        appendLE(UInt32(sampleRate))
        appendLE(UInt32(sampleRate * 2))
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        data.append(Data("data".utf8))
        appendLE(UInt32(byteCount))
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
    func start(
        autoFinish: Bool, quietThreshold: Double = 0.60,
        language: SpeechLanguage = .english, cloudAPIKey: String? = nil,
        _ result: @escaping (String?, Bool) -> Void
    ) async throws {
        let audioStart = onAudioStart
        let audioBuffer = onAudioBuffer
        let audioLevel = onAudioLevel
        let zeroAudio = onZeroAudio
        let speechEnd = onSpeechEnd
        let pause = onPause
        stop()
        onAudioStart = audioStart
        onAudioBuffer = audioBuffer
        onAudioLevel = audioLevel
        onZeroAudio = zeroAudio
        onSpeechEnd = speechEnd
        onPause = pause
        pausedText = ""
        endpoint = SpeechEndpoint(quietThreshold: quietThreshold)
        hasWords = false
        latestText = ""
        latestNormText = ""
        lastTextChangedAt = 0
        lastWordsChangedAt = 0
        notifiedSpeechEnd = false
        silentSeconds = 0
        sawNonZeroAudio = false
        warnedZeroAudio = false
        endTime = nil
        resultCallback = result
        notifyTimeout = {result(nil,true)}
        let token = id
        let useCloud = (language == .auto && cloudAPIKey?.isEmpty == false)
        cloudMode = useCloud
        cloudKey = useCloud ? cloudAPIKey : nil
        cloudSamples.removeAll(keepingCapacity: true)

        var activeRecognizer: SFSpeechRecognizer?
        if !useCloud {
            let preferredLocale: Locale = {
                switch language {
                case .russian: return Locale(identifier: "ru-RU")
                case .english: return Locale(identifier: "en-US")
                case .auto: return Locale.current
                }
            }()
            let candidate = SFSpeechRecognizer(locale: preferredLocale) ?? SFSpeechRecognizer()
            guard let recognizer = candidate, recognizer.supportsOnDeviceRecognition else {
                throw CaptureError.failed("On-device speech isn’t available for \(language.rawValue).")
            }
            let authorization = await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
            }
            guard token == id, !Task.isCancelled else { return }
            guard authorization == .authorized else {
                throw CaptureError.failed("Allow Speech Recognition and Microphone access in System Settings.")
            }
            activeRecognizer = recognizer
        }
        guard await VoiceIO.requestMic() else {
            throw CaptureError.failed("Allow Microphone access in System Settings.")
        }
        guard token == id, !Task.isCancelled else { return }

        var reqRef: SFSpeechAudioBufferRecognitionRequest?
        if activeRecognizer != nil {
            let r = SFSpeechAudioBufferRecognitionRequest()
            r.contextualStrings = SpeechEndpoint.contextStrings
            r.requiresOnDeviceRecognition = true
            r.shouldReportPartialResults = true
            request = r
            reqRef = r
        }
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw CaptureError.failed("No microphone input.")
        }
        let inputRate = Int(format.sampleRate.rounded())
        let strideStep = max(1, inputRate / 16_000)
        cloudSampleRate = max(8_000, inputRate / strideStep)
        onAudioStart?(inputRate)
        let tapSink = onAudioBuffer
        let levelSink = onAudioLevel
        let zeroSink = onZeroAudio
        node.installTap(onBus:0,bufferSize:1024,format:format) { [weak self] b,_ in
            reqRef?.append(b)
            tapSink?(b)
            guard b.frameLength > 0,let samples = b.floatChannelData?[0] else {return}
            let count = Int(b.frameLength)
            var energy = 0.0
            var peak = 0.0
            var downsampled: [Int16] = []
            if useCloud { downsampled.reserveCapacity(count / strideStep + 1) }
            for i in 0..<count {
                let x = Double(samples[i])
                energy += x * x
                let a = abs(x)
                if a > peak { peak = a }
                if useCloud && (i % strideStep == 0) {
                    let clamped = max(-1.0, min(1.0, x))
                    downsampled.append(Int16(clamped * 32767.0))
                }
            }
            let power = energy / Double(count)
            let duration = Double(count) / format.sampleRate
            levelSink?(min(1.0, Float(sqrt(power) * 8.0)))
            Task { @MainActor in
                guard let self,self.id == token,self.tapping else {return}
                if useCloud {
                    // Keep up to 25 seconds of audio for multilingual transcription.
                    if self.cloudSamples.count < self.cloudSampleRate * 25 {
                        self.cloudSamples.append(contentsOf: downsampled)
                    }
                    if self.endpoint.voiced >= 0.20 {
                        self.hasWords = true
                    }
                }
                if peak > 0 {
                    self.sawNonZeroAudio = true
                } else if !self.sawNonZeroAudio && !self.warnedZeroAudio {
                    self.silentSeconds += duration
                    if self.silentSeconds >= 1.5 {
                        self.warnedZeroAudio = true
                        zeroSink?()
                    }
                }
                guard autoFinish else {return}
                let incomplete = useCloud ? false : SpeechEndpoint.isIncomplete(self.latestText)
                if self.endpoint.observe(power:power,duration:duration,hasWords:self.hasWords,incomplete:incomplete) {
                    let endedAt = ProcessInfo.processInfo.systemUptime - self.endpoint.quiet
                    self.finish(trigger: "auto_pause", adjustedEnd: endedAt)
                } else if !useCloud, self.hasWords, self.lastWordsChangedAt > 0, !self.endpoint.ended {
                    // Transcript-stagnation fallback: even in loud rooms where mic energy stays high,
                    // auto-commit if normalized spoken words stop changing.
                    let staleLimit = incomplete ? 2.1 : 1.25
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - self.lastWordsChangedAt >= staleLimit {
                        self.finish(trigger: "auto_pause", adjustedEnd: self.lastWordsChangedAt)
                    } else if self.pausedText != self.latestText,
                        SpeechEndpoint.isShortPause(quiet: self.endpoint.quiet, sinceTextChanged: now - self.lastTextChangedAt)
                    {
                        self.pausedText = self.latestText
                        self.onPause?(self.latestText)
                    }
                }
            }
        }
        tapping = true
        engine.prepare()
        try engine.start()
        if let recognizer = activeRecognizer, let r = reqRef {
            recognition = recognizer.recognitionTask(with: r) { [weak self] response, error in
                let text = response?.bestTranscription.formattedString
                let final = response?.isFinal == true
                Task { @MainActor in
                    guard let self, self.id == token else { return }
                    if let text, !text.isEmpty {
                        let now = ProcessInfo.processInfo.systemUptime
                        if text != self.latestText {
                            self.latestText = text
                            self.lastTextChangedAt = now
                            let norm = Request.normalize(text)
                            if norm != self.latestNormText {
                                self.latestNormText = norm
                                self.lastWordsChangedAt = now
                            }
                        }
                        self.hasWords = true
                    }
                    let isTerminal = final || error != nil
                    if final && self.tapping { self.finish(trigger: "recognizer_final") }
                    let emittedText: String? = {
                        if let text, !text.isEmpty { return text }
                        if isTerminal && !self.latestText.isEmpty { return self.latestText }
                        return nil
                    }()
                    if isTerminal { self.stop() }
                    result(emittedText, isTerminal)
                }
            }
        }
    }
}
