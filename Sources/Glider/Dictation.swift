import AVFoundation
import Speech
import GliderCore

/// On-device speech recognition with explicit or silence-based finish. Only a final transcript can submit a command.
@MainActor final class Dictation {
    private let engine = AVAudioEngine()
    private var recognition: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var id = UUID()
    private var tapping = false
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
        finish(notify: false)
        recognition?.cancel()
        recognition = nil
        request = nil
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
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            tapping = false
        }
        request?.endAudio()
    }
    func start(autoFinish:Bool, quietThreshold:Double = 0.60, _ result: @escaping (String?, Bool) -> Void) async throws {
        let audioStart = onAudioStart
        let audioBuffer = onAudioBuffer
        let audioLevel = onAudioLevel
        let zeroAudio = onZeroAudio
        let speechEnd = onSpeechEnd
        stop()
        onAudioStart = audioStart
        onAudioBuffer = audioBuffer
        onAudioLevel = audioLevel
        onZeroAudio = zeroAudio
        onSpeechEnd = speechEnd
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
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else {
            throw CaptureError.failed("On-device speech isn’t available for this language.")
        }
        let authorization = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard token == id, !Task.isCancelled else { return }
        guard authorization == .authorized, await VoiceIO.requestMic() else {
            throw CaptureError.failed("Allow Speech Recognition and Microphone access in System Settings.")
        }
        guard token == id, !Task.isCancelled else { return }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.contextualStrings = SpeechEndpoint.contextStrings
        r.requiresOnDeviceRecognition = true
        r.shouldReportPartialResults = true
        request = r
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw CaptureError.failed("No microphone input.")
        }
        onAudioStart?(Int(format.sampleRate.rounded()))
        let tapSink = onAudioBuffer
        let levelSink = onAudioLevel
        let zeroSink = onZeroAudio
        node.installTap(onBus:0,bufferSize:1024,format:format) { [weak self] b,_ in
            r.append(b)
            tapSink?(b)
            guard b.frameLength > 0,let samples = b.floatChannelData?[0] else {return}
            let count = Int(b.frameLength)
            var energy = 0.0
            var peak = 0.0
            for i in 0..<count {
                let x = Double(samples[i])
                energy += x * x
                let a = abs(x)
                if a > peak { peak = a }
            }
            let power = energy / Double(count)
            let duration = Double(count) / format.sampleRate
            levelSink?(min(1.0, Float(sqrt(power) * 8.0)))
            Task { @MainActor in
                guard let self,self.id == token,self.tapping else {return}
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
                let incomplete = SpeechEndpoint.isIncomplete(self.latestText)
                if self.endpoint.observe(power:power,duration:duration,hasWords:self.hasWords,incomplete:incomplete) {
                    let endedAt = ProcessInfo.processInfo.systemUptime - self.endpoint.quiet
                    self.finish(trigger: "auto_pause", adjustedEnd: endedAt)
                } else if self.hasWords, self.lastWordsChangedAt > 0, !self.endpoint.ended {
                    // Transcript-stagnation fallback: even in loud rooms where mic energy stays high,
                    // auto-commit if normalized spoken words stop changing.
                    let staleLimit = incomplete ? 2.1 : 1.25
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - self.lastWordsChangedAt >= staleLimit {
                        self.finish(trigger: "auto_pause", adjustedEnd: self.lastWordsChangedAt)
                    }
                }
            }
        }
        tapping = true
        engine.prepare()
        try engine.start()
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
                if final && self.tapping { self.finish(trigger: "recognizer_final") }
                if final || error != nil { self.stop() }
                result(error == nil ? text : nil, final || error != nil)
            }
        }
    }
}
