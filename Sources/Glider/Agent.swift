import AppKit
import AVFoundation
import GliderCore
import SwiftUI

/// Everything the panel shows, and the loop that ties the model, the screen and the hands together.
@MainActor
final class Agent: ObservableObject {
    enum ActionSpeed: String, CaseIterable {
        case fast = "Fast"
        case balanced = "Balanced"
        case careful = "Careful"
        var pointerDuration: Double {
            switch self {
            case .fast: return 0.065
            case .balanced: return 0.14
            case .careful: return 0.22
            }
        }
        var quietThreshold: Double {
            switch self {
            case .fast: return 0.46
            case .balanced: return 0.75
            case .careful: return 0.90
            }
        }
    }

    enum Phase: Equatable {
        case idle, connecting, listening, thinking, acting, paused, needsYou
        case failed(String)
    }

    struct Pending: Identifiable {
        let id = UUID()
        let reason: String
        let resolve: (Bool) -> Void
    }

    @Published var phase: Phase = .idle
    @Published var said = ""  // live transcript / current status
    @Published var reply = ""  // Glider's persistent ChatGPT-style answer shown only for answers/explanations
    @Published var replyIsAnswer = false
    @Published var replyID = 0
    @Published var replyStyle: ReplyStyle = {
        guard let data = UserDefaults.standard.data(forKey: "replyStyle"),
            let decoded = try? JSONDecoder().decode(ReplyStyle.self, from: data)
        else { return .default }
        return decoded.clamped()
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(replyStyle) {
                UserDefaults.standard.set(data, forKey: "replyStyle")
            }
        }
    }
    @Published var queuedCount = 0  // number of follow-up voice commands queued while Glider is working
    @Published var activity: [String] = []  // last few actions
    @Published var micOn = UserDefaults.standard.object(forKey: "micOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(micOn, forKey: "micOn") }
    }
    @Published var speechLanguage = SpeechLanguage(rawValue: UserDefaults.standard.string(forKey: "speechLanguage") ?? "") ?? .english {
        didSet { UserDefaults.standard.set(speechLanguage.rawValue, forKey: "speechLanguage") }
    }
    @Published var wakeWordRequired = UserDefaults.standard.bool(forKey: "wakeWordRequired") {
        didSet { UserDefaults.standard.set(wakeWordRequired, forKey: "wakeWordRequired") }
    }
    @Published var wakeActive = false
    @Published var pending: Pending?
    @Published var permissions = Permissions.current()
    @Published var demoRunning = false

    var model = UserDefaults.standard.string(forKey: "model") ?? Realtime.defaultModel
    var voice = UserDefaults.standard.string(forKey: "voice") ?? "marin"

    @Published var mode = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .budget {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "engine") }
    }
    @Published var aiProvider = AIProvider(rawValue: UserDefaults.standard.string(forKey: "aiProvider") ?? "") ?? .openai {
        didSet { UserDefaults.standard.set(aiProvider.rawValue, forKey: "aiProvider") }
    }
    @Published var customModel = UserDefaults.standard.string(forKey: "customModel") ?? "" {
        didSet { UserDefaults.standard.set(customModel, forKey: "customModel") }
    }
    @Published var customDetailModel = UserDefaults.standard.string(forKey: "customDetailModel") ?? "" {
        didSet { UserDefaults.standard.set(customDetailModel, forKey: "customDetailModel") }
    }
    @Published var customBaseURL = UserDefaults.standard.string(forKey: "customBaseURL") ?? "" {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: "customBaseURL") }
    }
    @Published var executionMode = ExecutionMode(rawValue: UserDefaults.standard.string(forKey: "executionMode") ?? "") ?? .drive {
        didSet { UserDefaults.standard.set(executionMode.rawValue, forKey: "executionMode") }
    }
    @Published var preferOfflineTTS: Bool = UserDefaults.standard.object(forKey: "preferOfflineTTS") as? Bool ?? false {
        didSet { UserDefaults.standard.set(preferOfflineTTS, forKey: "preferOfflineTTS") }
    }
    @Published var privateModeBundleID: String = UserDefaults.standard.string(forKey: "privateModeBundleID") ?? "" {
        didSet {
            UserDefaults.standard.set(privateModeBundleID, forKey: "privateModeBundleID")
            if privateModeBundleID != oldValue { resetSession() }
            capturer.privateBundleID = privateModeBundleID.isEmpty ? nil : privateModeBundleID
        }
    }
    @Published var privateModeAppName: String = UserDefaults.standard.string(forKey: "privateModeAppName") ?? "" {
        didSet { UserDefaults.standard.set(privateModeAppName, forKey: "privateModeAppName") }
    }
    @Published var appNotesEnabled: Bool = UserDefaults.standard.object(forKey: "appNotesEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(appNotesEnabled, forKey: "appNotesEnabled") }
    }
    @Published var appNotes: AppNotesStore = AppNotesStore.load()
    @Published var hotkeyConfig: HotkeyConfig = {
        if let data = UserDefaults.standard.data(forKey: "hotkeyConfig"),
            let cfg = try? JSONDecoder().decode(HotkeyConfig.self, from: data), cfg.isValid
        {
            return cfg
        }
        return .defaultToggle
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(hotkeyConfig) {
                UserDefaults.standard.set(data, forKey: "hotkeyConfig")
            }
            onHotkeyConfigChange?(hotkeyConfig)
        }
    }
    var onHotkeyConfigChange: ((HotkeyConfig) -> Void)?
    @Published var actionSpeed = ActionSpeed(rawValue: UserDefaults.standard.string(forKey: "actionSpeed") ?? "") ?? .fast {
        didSet { UserDefaults.standard.set(actionSpeed.rawValue, forKey: "actionSpeed") }
    }

    func activeRouterConfig() -> RouterConfig? {
        guard mode != .local else { return nil }
        let key = KeyStore.load(for: aiProvider) ?? ""
        let cfg = RouterConfig(
            provider: aiProvider,
            apiKey: key,
            model: customModel,
            detailModel: customDetailModel,
            baseURL: customBaseURL)
        return cfg.isReady ? cfg : nil
    }

    var activeProviderBadge: String {
        if mode == .local { return "Local" }
        if mode == .live { return "Live" }
        if activeRouterConfig() == nil { return "Local" }
        return aiProvider.shortName
    }

    func saveAppNotes() {
        try? appNotes.save()
    }

    func activeAppNotesPrompt(for focus: Focus?) -> String? {
        let appName = focus.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.localizedName }
        return appNotes.promptBlock(forBundle: focus?.bundle, appName: appName, enabled: appNotesEnabled)
    }

    func handleHotkeyPress() {
        if hotkeyConfig.isPushToTalk {
            if !isOn {
                start(listen: true)
            } else if !dictating && mode != .live {
                dictate()
            }
        } else {
            toggle()
        }
    }

    func handleHotkeyRelease() {
        guard hotkeyConfig.isPushToTalk, isOn, dictating, mode != .live else { return }
        dictate()  // Finishes current dictation turn immediately on key release
    }
    @Published var isOn = false
    @Published var dictating = false
    @Published var lastCost = ""
    @Published var recording = false
    @Published var recordingPath = ""
    @Published var micLevel: Float = 0
    @Published var inputMutedDevice: String?
    struct ScreenSnapshot {
        let capturedAt: TimeInterval
        let origin: Focus?
        let frame: Frame
        let fingerprint: [UInt8]
        let elements: [ScreenElement]
        func isFresh(for current: Focus?) -> Bool {
            guard let origin, let current, origin.window != nil,
                ProcessInfo.processInfo.systemUptime - capturedAt < 1.25,
                origin.pid == current.pid, origin.display == current.display, origin.bounds == current.bounds
            else { return false }
            return origin.valid()
        }
        /// Pixel-verified reuse: allows reusing OCR/AX elements up to 6s later when a live frame check confirms
        /// the screen pixels have not changed.
        func matchesPixels(of freshFrame: Frame, for current: Focus?) -> Bool {
            guard !elements.isEmpty, let origin, let current,
                ProcessInfo.processInfo.systemUptime - capturedAt < 6.0,
                origin.pid == current.pid, origin.display == current.display, origin.bounds == current.bounds,
                frame.mapping == freshFrame.mapping
            else { return false }
            let freshFP = freshFrame.fingerprint(around: nil)
            return !FrameGate.differs(fingerprint, freshFP, pixelThreshold: 8, fraction: 0.004)
        }
    }
    private struct QueuedCommand {
        let text: String
        let spokenAt: TimeInterval?
        let fromDictation: Bool
    }
    let recorder = SessionRecorder()
    private var resumeDictation: Task<Void, Never>?
    private var warmScreenTask: Task<Void, Never>?
    var screenSnapshot: ScreenSnapshot?
    private var ignoreTakeoverUntil: TimeInterval = 0
    private var currentCommandText = ""
    private var currentCommandSteps: [String] = []
    private var lastCommandContext: (command: String, at: TimeInterval, steps: [String])?
    @Published var aiSession = AISession()
    @Published var sessionStorageError = false
    @Published var rememberSession = UserDefaults.standard.bool(forKey: "rememberAISession") {
        didSet {
            guard fixturePID == nil else { return }
            UserDefaults.standard.set(rememberSession, forKey: "rememberAISession")
            if rememberSession { persistSession() }
            else {
                sessionScope = nil
                aiSession = AISession()
                sessionStorageError = !SessionMemory.save(aiSession)
            }
        }
    }
    var sessionScope: (String, String)?
    var excludeFromSession = false
    private struct PausedCommand {
        let id = UUID()
        let parent: UUID?
        let text: String
        let tail: [QueuedCommand]
        let focus: Focus
        let mode: ExecutionMode
        let engine: Engine
        let lockedApp: String
        let visual: VisualCheckpoint?
        let at = ProcessInfo.processInfo.systemUptime
    }
    @Published private(set) var pausedCount = 0
    @Published var visualStatus: VisualStatus?
    private var visualRun: VisualRun?
    func bindVisualRun(_ run: VisualRun, focus: Focus) {
        visualRun = run
        instructionFocus = focus
    }
    @Published var visualState: ScreenMotion.State?
    @Published var recoveryLabel: String?
    var recoveryAttempts = 0
    @Published var timeline = ExecutionTimeline()
    private var pausedCommands: [PausedCommand] = [] {
        didSet { pausedCount = pausedCommands.count }
    }
    private var returnTo: UUID?
    private var correction = StreamingCorrection()
    private var correctionParent: UUID?
    private var activeInstruction: String?
    private var instructionFocus: Focus?
    private var commandQueue: [QueuedCommand] = []
    private var isExecutingCommand = false
    var lastTurnWasAnswer = false
    private var clauseSplitter = StreamingClauseSplitter()
    private var joiner = UtteranceJoiner()
    private var joinerTimeout: Task<Void, Never>?
    var pageHint: PageHint?
    var isChoosingVideo = false
    var lastRepeatable: (intent: NaturalIntent, at: TimeInterval)?
    private var dictationJob: Task<Void, Never>?
    private var dictationToken = UUID()
    private var wakeFollowUpUntil: TimeInterval = 0
    private var ttsPlayer: AVAudioPlayer?
    private var ttsTask: Task<Void, Never>?
    private var dictationTargetLanguage: String?
    private var dictationTargetPID: pid_t?
    private var dictationLastTyped = ""
    private var dictationUpdatedAt: TimeInterval = 0
    var recentAppPIDs: [pid_t] = []
    private var appObserver: NSObjectProtocol?
    let overlay = Overlay()
    let capturer = ScreenCapturer()
    let hands = InputExecutor()
    private let voiceIO = VoiceIO()
    private let speech = Dictation()
    private var connection: RealtimeConnection?
    private var turn = TurnGuard()
    private var job: Task<Void, Never>?
    private var idleStop: Task<Void, Never>?
    var times = StepTimes()
    var listing: WindowListing?
    @Published var listedControls: [String] = []
    private var priming: Task<Void, Never>?
    private var started = ProcessInfo.processInfo.systemUptime
    func clearListing() {
        listing = nil
        listedControls = []
    }
    private var dollars: Double? = 0
    private var liveFrame: Frame?
    private var liveFocus: Focus?
    private var ready = false
    private var waiting = false
    private var liveSteps = 0
    private var liveTyped: String?
    private var liveMic = false
    private var liveCall: (String, String, String)?
    private var duplicateCall = false
    private var spokenTurn = false
    private var visionReady = false
    let fixturePID: pid_t?

    init(fixturePID: pid_t? = nil) {
        self.fixturePID = fixturePID
        workflows = Workflows(fixturePID == nil ? .standard : nil)
        useAppleModel = fixturePID == nil && UserDefaults.standard.bool(forKey: "useAppleModel")
        rememberWorkflows = fixturePID == nil && UserDefaults.standard.bool(forKey: "rememberWorkflows")
        if fixturePID != nil { _mode = Published(initialValue: .local) }
        if fixturePID == nil && !UserDefaults.standard.bool(forKey: "v06PrimeVisionMigrated") {
            UserDefaults.standard.set(true, forKey: "primeVision")
            UserDefaults.standard.set(true, forKey: "v06PrimeVisionMigrated")
            primeVision = true
        }
        if fixturePID == nil {
            if rememberSession, let saved = SessionMemory.read() {
                aiSession = saved
                expireSession()
            }
            let myPID = ProcessInfo.processInfo.processIdentifier
            if let front = NSWorkspace.shared.frontmostApplication,
                front.activationPolicy == .regular, front.processIdentifier != myPID
            {
                recentAppPIDs = [front.processIdentifier]
            }
            appObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                    app.activationPolicy == .regular,
                    app.processIdentifier != myPID
                else { return }
                let pid = app.processIdentifier
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.recentAppPIDs.removeAll { $0 == pid }
                    self.recentAppPIDs.insert(pid, at: 0)
                    if self.recentAppPIDs.count > 12 { self.recentAppPIDs.removeLast() }
                }
            }
        }
        Task { [weak self] in
            await Task.detached(priority: .utility) { LocalVision.warm() }.value
            self?.visionReady = true
        }
    }
    private var sessionModel = ""
    let windowIndex = WindowIndex()
    var preparationCapture: ScreenCapturer {capturer}
    var warmingDisplay = false
    var prediction: Task<Void,Never>?
    var preview: Preparation?
    var fileResults: FileResults?
    private let narrator = AVSpeechSynthesizer()
    private var speechEnded:TimeInterval?
    var autoFinish = UserDefaults.standard.object(forKey: "autoFinish") as? Bool ?? true
    var speakResults = UserDefaults.standard.bool(forKey:"speakResults")
    var primeVision = UserDefaults.standard.object(forKey: "primeVision") as? Bool ?? true
    var preferDetail = UserDefaults.standard.bool(forKey:"preferDetail")
    var confirmEveryAction = UserDefaults.standard.bool(forKey: "confirmEveryAction")
    var continuousVoice = UserDefaults.standard.object(forKey: "continuousVoice") as? Bool ?? true
    var sessionRecordingEnabled = UserDefaults.standard.bool(forKey: "sessionRecordingEnabled")
    var strictConfirmations: Bool { fixturePID != nil || actionSpeed == .careful || confirmEveryAction }
    var fullAccessMode: Bool { !strictConfirmations && actionSpeed == .fast }
    private(set) var usedPreparation = false
    let workflows: Workflows
    var useAppleModel: Bool
    var rememberWorkflows: Bool
    var completed = 0

    func startRecording(directory: URL? = nil) {
        guard fixturePID == nil else { return }
        do {
            let dir = try recorder.startSession(
                baseDirectory: directory,
                settings: [
                    "mode": mode.rawValue,
                    "action_speed": actionSpeed.rawValue,
                    "continuous_voice": continuousVoice,
                    "auto_finish": autoFinish,
                    "prime_vision": primeVision,
                    "prefer_detail": preferDetail,
                    "use_apple_model": useAppleModel,
                    "remember_workflows": rememberWorkflows,
                    "speak_results": speakResults,
                    "speech_language": speechLanguage.rawValue,
                    "wake_word_required": wakeWordRequired,
                    "live_model": model,
                    "live_voice": voice,
                    "perm_ax": permissions.control,
                    "perm_screen": permissions.screen,
                    "perm_mic": permissions.mic,
                ])
            recording = true
            recordingPath = dir.path
            log("Logging → \(dir.lastPathComponent)")
        } catch {
            log("Couldn’t start log: \(error.localizedDescription)")
        }
    }
    func stopRecording() {
        guard recording else { return }
        let saved = recorder.sessionURL?.lastPathComponent ?? ""
        recorder.stopSession()
        recording = false
        log("Saved log · \(saved)")
    }


    func start(listen: Bool = true) {
        guard !isOn, !demoRunning else { return }
        refreshPermissions()
        refreshInputMute()
        if fixturePID == nil && listen { micOn = true }
        isOn = true
        activity = []
        said = ""
        lastCost = ""
        micLevel = 0
        if fixturePID == nil {
            overlay.rebuild()
            overlay.setActive(true)
        }
        phase = .listening
        recorder.recordDiagnostic(
            "start",
            details: [
                "mode": mode.rawValue,
                "mic_on": micOn,
                "perm_ax": permissions.control,
                "perm_screen": permissions.screen,
                "perm_mic": permissions.mic,
            ])
        if mode == .live {
            connect()
        } else if fixturePID == nil && listen {
            said = "Listening… just speak."
            dictate()
        } else {
            said = "Ready."
        }
    }
    func dismissReply() {
        reply = ""
        replyIsAnswer = false
        replyID += 1
    }

    private func stopDictationOnly() {
        dictationToken = UUID()
        dictationJob?.cancel()
        dictationJob = nil
        resumeDictation?.cancel()
        resumeDictation = nil
        warmScreenTask?.cancel()
        warmScreenTask = nil
        dictating = false
        micLevel = 0
        speech.stop()
    }

    private func stopTTS() {
        ttsTask?.cancel()
        ttsTask = nil
        ttsPlayer?.stop()
        ttsPlayer = nil
        if narrator.isSpeaking { narrator.stopSpeaking(at: .immediate) }
    }

    private func cancelWork(keepPreparedDisplay: Bool = false, stopDictation: Bool = true) {
        visualRun = nil
        visualStatus = nil
        visualState = nil
        recoveryLabel = nil
        prediction?.cancel()
        prediction = nil
        preview = nil
        if warmingDisplay && !keepPreparedDisplay { preparationCapture.stop() }
        warmingDisplay = false
        speechEnded = nil
        stopTTS()
        priming?.cancel()
        priming = nil
        timeline.closeRunning(.cancelled)
        returnTo = nil
        turn.invalidate()
        job?.cancel()
        job = nil
        isExecutingCommand = false
        activeInstruction = nil
        instructionFocus = nil
        idleStop?.cancel()
        if stopDictation {
            stopDictationOnly()
            joinerTimeout?.cancel()
            joiner.reset()
            clauseSplitter.reset()
            correction = StreamingCorrection()
            correctionParent = nil
            commandQueue.removeAll()
            queuedCount = 0
        }
        pending?.resolve(false)
        pending = nil
        liveFrame = nil
        liveFocus = nil
        liveCall = nil
        duplicateCall = false
        liveTyped = nil
        waiting = false
        spokenTurn = false
        liveSteps = 0
    }
    func stop(reason: String? = nil, clearSession: Bool = true) {
        if clearSession { resetSession() }
        pausedCommands.removeAll()
        lastCommandContext = nil
        pageHint = nil
        recorder.recordDiagnostic("stop", details: ["reason": reason ?? "", "phase": "\(phase)"])
        if phase == .thinking || phase == .acting || phase == .needsYou {
            recorder.finishTurn(
                outcome: reason ?? "Stopped.", completedSteps: completed, times: times, dollars: dollars,
                costLabel: lastCost.isEmpty ? "$0 API" : lastCost, cancelled: true)
        } else if dictating {
            recorder.abortDictation(reason: reason ?? "Stopped.")
        }
        cancelWork()
        screenSnapshot = nil
        clearListing()
        windowIndex.reset()
        fileResults = nil
        capturer.stop()
        connection?.close()
        connection = nil
        ready = false
        micLevel = 0
        voiceIO.stop()
        overlay.setActive(false)
        overlay.clear()
        isOn = false
        wakeActive = false
        wakeFollowUpUntil = 0
        phase = .idle
        demoRunning = false
        said = reason ?? ""
    }
    func toggle() { isOn || demoRunning ? stop(reason: "Stopped.") : start() }
    func personTookOver(moveOnly: Bool = false) {
        guard isOn else { return }
        // Ignore mouse movement right after clicking Allow or while interacting with Glider's own visible pill.
        // Skip click-through windows (Overlay and Panel's transparent canvas have ignoresMouseEvents == true).
        if ProcessInfo.processInfo.systemUptime < ignoreTakeoverUntil { return }
        if NSApp.windows.contains(where: {
            $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(NSEvent.mouseLocation)
        }) { return }
        // In Background and Guide modes, the user keeps working with their own mouse/keyboard without pausing Glider.
        if executionMode == .background || executionMode == .guide { return }
        // Never cancel while Glider is only thinking just because the user brushed the trackpad.
        if moveOnly && phase == .thinking && visualRun == nil { return }
        guard phase == .acting || phase == .thinking else { return }
        if !currentCommandText.isEmpty {
            lastCommandContext = (currentCommandText, ProcessInfo.processInfo.systemUptime, currentCommandSteps)
        }
        if mode == .live {
            stop(reason: "You have control. Start again to resume.")
            return
        }
        let costText = dollars.map { $0 == 0 ? "$0 API" : String(format: "~$%.6f API", $0) } ?? "API cost unknown"
        recorder.finishTurn(
            outcome: "You have control. Speak whenever you're ready.", completedSteps: completed,
            times: times, dollars: dollars, costLabel: costText, cancelled: true)
        cancelWork()
        clearListing()
        windowIndex.reset()
        fileResults = nil
        capturer.stop()
        phase = .paused
        said = "Paused — you have control. Speak whenever you're ready."
        if micOn && continuousVoice && permissions.mic && fixturePID == nil {
            resumeDictation?.cancel()
            resumeDictation = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled, let self, self.isOn, self.mode != .live, self.micOn,
                    self.phase == .paused, !self.dictating, self.pending == nil
                else { return }
                self.dictate(preserveStatus: true)
            }
        }
    }
    func check(_ token: UInt64) throws {
        guard isOn, turn.accepts(token), !Task.isCancelled else { throw CancellationError() }
    }
    private func begin() {
        sessionScope = nil
        excludeFromSession = false
        recoveryAttempts = 0
        visualState = nil
        recoveryLabel = nil
        phase = .thinking
        started = ProcessInfo.processInfo.systemUptime
        timeline.start(mode == .live ? "Live turn" : "Command", now: started)
        times = StepTimes(now: started)
        completed = 0
        usedPreparation = false
        lastTurnWasAnswer = false
        dollars = 0
        lastCost = ""
        said = ""
    }
    func bill(_ amount: Double?) {
        if let amount, let d = dollars { dollars = d + amount } else { dollars = nil }
    }
    private func speakReply(_ text: String) {
        guard fixturePID == nil, !text.isEmpty else { return }
        stopTTS()
        let wasDictating = dictating
        if wasDictating { stopDictationOnly() }
        let cleanText = String(text.prefix(500))
        ttsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var playedCloud = false
            if !self.preferOfflineTTS,
                let key = KeyStore.load(for: .openai), !key.isEmpty, self.mode != .local,
                let mp3 = try? await Router.synthesizeSpeech(key: key, text: cleanText, voice: self.voice),
                !Task.isCancelled,
                let player = try? AVAudioPlayer(data: mp3)
            {
                self.ttsPlayer = player
                player.prepareToPlay()
                if player.play() {
                    playedCloud = true
                    while player.isPlaying && !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                }
                self.ttsPlayer = nil
            }
            if !playedCloud && !Task.isCancelled {
                let utt = AVSpeechUtterance(string: cleanText)
                self.narrator.speak(utt)
                while self.narrator.isSpeaking && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
            guard !Task.isCancelled, self.isOn, self.mode != .live, self.micOn,
                self.continuousVoice, self.permissions.mic, !self.dictating, self.pending == nil
            else { return }
            self.dictate(preserveStatus: true)
        }
    }
    private func finish(_ message: String, error: String? = nil, cancelled: Bool = false) {
        visualRun = nil
        visualStatus = nil
        timeline.closeRunning(cancelled ? .cancelled : error == nil ? .finished : .failed)
        screenSnapshot = nil
        job = nil
        isExecutingCommand = false
        activeInstruction = nil
        instructionFocus = nil
        if cancelled || error != nil {
            lastCommandContext = nil
            recorder.recordRoute("stopped", detail: "Discarded \(commandQueue.count) pending steps")
            commandQueue.removeAll()
            queuedCount = 0
            pageHint = nil
        }
        said = message
        // Show the reply card ONLY for real Q&A / ChatGPT answers or longer explanations — never spam a bubble after routine actions.
        if lastTurnWasAnswer && !message.isEmpty {
            replyIsAnswer = true
            reply = message
            replyID += 1
        }
        phase = .listening
        liveFrame = nil
        liveFocus = nil
        lastCost = dollars.map { $0 == 0 ? "$0 API" : String(format: "~$%.6f API", $0) } ?? "API cost unknown"
        if !currentCommandText.isEmpty && !cancelled && error == nil && !currentCommandSteps.isEmpty {
            lastCommandContext = (currentCommandText, ProcessInfo.processInfo.systemUptime, currentCommandSteps)
        }
        if !cancelled && error == nil && !currentCommandText.isEmpty {
            recordTurnMemory(command: currentCommandText, outcome: message)
        }
        recorder.finishTurn(
            outcome: message, completedSteps: completed, times: times, dollars: dollars,
            costLabel: lastCost, error: error, cancelled: cancelled)
        if usedPreparation { log("Prepared locally before submit") }
        let shouldSpeak = speakResults && fixturePID == nil && !cancelled && error == nil
            && (lastTurnWasAnswer || (!dictating && completed > 0))
        if let speechEnded {
            if let dispatch = times.offsets[.dispatch] {
                log(String(format:"Speech end to dispatch ~%.0f ms", max(0,started-speechEnded)*1000+dispatch))
            }
        }
        if !times.summary.isEmpty { log(times.summary) }
        log(
            String(format: "Total %.0f ms · ", (ProcessInfo.processInfo.systemUptime - started) * 1000)
                + lastCost)
        // If more commands are already queued from live streaming or follow-ups, execute the next one immediately!
        if isOn && !cancelled && error == nil && !commandQueue.isEmpty {
            drainCommandQueue()
            return
        }
        if let parent = returnTo {
            returnTo = nil
            if !cancelled, error == nil, times.offsets[.verified] != nil, pausedCommands.last?.id == parent,
                resumePaused(automatic: true, spokenAt: speechEnded) { return }
        }
        if shouldSpeak {
            speakReply(lastTurnWasAnswer ? message : (message.hasPrefix("Verified") ? "Done." : message))
            return
        }
        let epoch = turn.epoch
        idleStop?.cancel()
        idleStop = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, self.turn.accepts(epoch), self.phase == .listening { self.capturer.stop() }
        }
        resumeDictation?.cancel()
        if speechEnded != nil && isOn && mode != .live && micOn && continuousVoice && permissions.mic && fixturePID == nil && !dictating {
            resumeDictation = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.isOn, self.mode != .live, self.micOn,
                    !self.dictating, self.pending == nil
                else { return }
                self.dictate(preserveStatus: true)
            }
        }
    }
    private static func stripWakeWordIfPresent(_ raw: String) -> (matched: Bool, command: String) {
        WakeWordMatcher.strip(raw)
    }
    private func bumpWakeWindow() {
        wakeFollowUpUntil = ProcessInfo.processInfo.systemUptime + 25.0
        wakeActive = true
    }
    /// The child owns its return address. A separate later command must never wake a stale parent.
    @discardableResult
    private func resumePaused(automatic: Bool, spokenAt: TimeInterval?) -> Bool {
        guard !isExecutingCommand else { said = "Finish or cancel this task first."; return false }
        guard let saved = pausedCommands.last else { said = "No task is paused."; return false }
        guard ProcessInfo.processInfo.systemUptime - saved.at < 60, saved.focus.valid(),
            executionMode == saved.mode, mode == saved.engine, privateModeBundleID == saved.lockedApp
        else {
            if automatic {
                said = "Return to the original window and say “resume task”."
            } else {
                pausedCommands.removeLast()
                said = "The paused task expired or its window changed. Ask again."
            }
            return false
        }
        pausedCommands.removeLast()
        screenSnapshot = nil
        windowIndex.reset()
        submit(saved.text, spokenAt: spokenAt, expectedFocus: saved.focus, fromDictation: spokenAt != nil,
            preserveDictation: true, parent: saved.parent, checkpoint: saved.visual)
        if isExecutingCommand { commandQueue = saved.tail; queuedCount = commandQueue.count }
        return isExecutingCommand
    }

    private func canPushInterruption() -> Bool {
        let cutoff = ProcessInfo.processInfo.systemUptime - 60
        pausedCommands.removeAll { $0.at < cutoff }
        guard pausedCommands.count < 8 else {
            said = "Eight tasks are paused. Drop a previous task before interrupting again."
            return false
        }
        return true
    }

    private func suspendCurrent() -> UUID? {
        let visual = visualRun?.state
        let resumable = visual != nil && phase != .acting && visual?.progress.pending == nil
        guard let activeInstruction, resumable || (times.offsets[.dispatch] == nil && completed == 0),
            let focus = instructionFocus, focus.window != nil, focus.valid(), pausedCommands.count < 8
        else { return nil }
        let saved = PausedCommand(parent: returnTo, text: activeInstruction, tail: commandQueue, focus: focus,
            mode: executionMode, engine: mode, lockedApp: privateModeBundleID, visual: visual)
        pausedCommands.append(saved)
        if visual != nil {
            let id = saved.id
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                self?.pausedCommands.removeAll { $0.id == id }
            }
        }
        return saved.id
    }

    private func interruptCurrent(spokenAt: TimeInterval?) {
        if isExecutingCommand {
            recorder.finishTurn(outcome: "Interrupted by user.", completedSteps: completed, times: times,
                dollars: dollars, costLabel: lastCost, cancelled: true)
        }
        timeline.closeRunning(.interrupted)
        cancelWork(stopDictation: spokenAt == nil && dictating)
        commandQueue.removeAll()
        queuedCount = 0
        lastCommandContext = nil
        joinerTimeout?.cancel()
        joiner.reset()
        screenSnapshot = nil
        pageHint = nil
        clearListing()
        windowIndex.reset()
        fileResults = nil
        phase = .listening
    }

    private func runReplacement(_ text: String, spokenAt: TimeInterval?, parent: UUID?) {
        let steps = StreamingClauseSplitter.splitChainedFinal(text)
        guard let first = steps.first, isOn else { return }
        submit(first, spokenAt: spokenAt, fromDictation: spokenAt != nil, preserveDictation: true, parent: parent)
        guard isExecutingCommand else { return }
        commandQueue = steps.dropFirst().map { QueuedCommand(text: $0, spokenAt: spokenAt, fromDictation: spokenAt != nil) }
        queuedCount = commandQueue.count
    }

    /// Called only on user input, after wake-word filtering. Never interpret model output as steering.
    private func steer(_ text: String, spokenAt: TimeInterval? = nil) -> Bool {
        guard let directive = TaskSteering(text, active: activeInstruction) else { return false }
        if directive == .stop { stop(reason: "Stopped."); return true }
        guard mode != .live else { return false }
        guard isOn else { return true }
        switch directive {
        case .resume:
            resumePaused(automatic: false, spokenAt: spokenAt)
        case .dropPrevious:
            if let dropped = pausedCommands.popLast() {
                if returnTo == dropped.id { returnTo = dropped.parent }
                said = "Removed the previous task."
            } else { said = "No task is paused." }
        case .discard:
            let hadParent = returnTo != nil && returnTo == pausedCommands.last?.id
            interruptCurrent(spokenAt: spokenAt)
            if hadParent { resumePaused(automatic: true, spokenAt: spokenAt) }
            else { said = "Task cancelled." }
        case .replace(let replacement):
            let parent = returnTo
            interruptCurrent(spokenAt: spokenAt)
            runReplacement(replacement, spokenAt: spokenAt, parent: parent)
        case .interrupt(let child):
            guard canPushInterruption() else { return true }
            let parent = suspendCurrent()
            interruptCurrent(spokenAt: spokenAt)
            runReplacement(child, spokenAt: spokenAt, parent: parent)
        case .pause:
            guard isExecutingCommand else { said = "No task is running."; return true }
            guard canPushInterruption() else { return true }
            let saved = suspendCurrent()
            interruptCurrent(spokenAt: spokenAt)
            said = saved == nil ? "Stopped. I can’t safely replay this step."
                : "Paused. Say “resume task” in this window within a minute."
        case .stop: break
        }
        return true
    }

    /// Receives cumulative recognizer hypotheses. The first correction cancels the obsolete
    /// task before waiting for a revised verb or destination. No partial can approve a review.
    func handleCorrection(_ text: String, event: StreamingCorrection.Event, at time: TimeInterval) -> Bool {
        guard isOn, mode != .live else { return false }
        let update = correction.update(text, active: activeInstruction, event: event)
        defer {
            if event == .final { correction = StreamingCorrection(); correctionParent = nil }
        }
        switch update {
        case .pass: return false
        case .hold: return true
        case .stop: stop(reason: "Stopped.")
        case .append(let tail):
            for step in tail { enqueueVoiceCommand(step, spokenAt: time, fromDictation: true) }
        case .cancel, .replace:
            if isExecutingCommand { correctionParent = returnTo }
            interruptCurrent(spokenAt: time)
            clauseSplitter.reset()
            if case .replace(let replacement) = update {
                runReplacement(replacement, spokenAt: time, parent: correctionParent)
            } else {
                said = "Listening for the correction…"
            }
        }
        return true
    }

    private func enqueueVoiceCommand(_ text: String, spokenAt: TimeInterval?, fromDictation: Bool) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, isOn else { return }
        if steer(clean, spokenAt: spokenAt) { return }
        if !isExecutingCommand && commandQueue.isEmpty {
            submit(clean, spokenAt: spokenAt, expectedFocus: nil, fromDictation: fromDictation, preserveDictation: true)
        } else {
            commandQueue.append(QueuedCommand(text: clean, spokenAt: spokenAt, fromDictation: fromDictation))
            queuedCount = commandQueue.count
            log("Queued: \(clean)")
            if !isExecutingCommand {
                drainCommandQueue()
            }
        }
    }
    private func drainCommandQueue() {
        guard !isExecutingCommand, isOn, !commandQueue.isEmpty else {
            queuedCount = commandQueue.count
            return
        }
        let next = commandQueue.removeFirst()
        queuedCount = commandQueue.count
        submit(next.text, spokenAt: next.spokenAt, expectedFocus: nil, fromDictation: next.fromDictation, preserveDictation: true, parent: returnTo)
    }
    func dictate(preserveStatus: Bool = false) {
        if dictating {
            speech.finish()
            said = "Finishing…"
            return
        }
        guard mode != .live, !demoRunning else { return }
        if !isOn { start(listen: false) }
        if fixturePID == nil && !micOn { micOn = true }
        // Only cancel active execution when starting fresh from idle; never interrupt an already-running command
        // when restarting continuous listening in the background!
        if !preserveStatus && !isExecutingCommand {
            cancelWork()
        } else {
            stopDictationOnly()
        }
        stopTTS()
        clauseSplitter.reset()
        correction = StreamingCorrection()
        correctionParent = nil
        dictating = true
        if !isExecutingCommand { phase = .listening }
        if !preserveStatus {
            said = wakeWordRequired
                ? "Listening for “Hey Glider”…"
                : (autoFinish ? "Listening… just speak." : "Listening… click Finish when done.")
        }
        let dToken = UUID()
        dictationToken = dToken
        let initialFocus = Focus()
        if let initialFocus, permissions.control, !isExecutingCommand {
            windowIndex.prepare(initialFocus)
        }
        if fixturePID == nil {
            capturer.privateBundleID = privateModeBundleID.isEmpty ? nil : privateModeBundleID
            if mode == .budget, let cfg = activeRouterConfig() {
                Router.warmConnection(config: cfg)
            }
            if primeVision && permissions.screen && !isExecutingCommand {
                warmScreenSnapshot(focus: initialFocus)
            }
        }
        speech.onAudioLevel = { [weak self] level in
            Task { @MainActor [weak self] in self?.micLevel = level }
        }
        speech.onZeroAudio = { [weak self] in
            guard let self, self.dictating else { return }
            self.refreshInputMute()
            self.recorder.recordDiagnostic(
                "dictation_zero_audio",
                details: ["muted_device": self.inputMutedDevice ?? ""])
            if let device = self.inputMutedDevice {
                self.said = "\(device) is muted on your Mac. Click Unmute above."
            } else {
                self.said = "No sound reaching the mic. Check your input device in System Settings → Sound."
            }
        }
        if recorder.isRecording && !isExecutingCommand {
            recorder.beginDictationTurn(
                mode: mode.rawValue, autoFinish: autoFinish, focusBundle: initialFocus?.bundle ?? "desktop")
            let rec = recorder
            speech.onAudioStart = { [weak rec] rate in rec?.attachDictationAudio(sampleRate: rate) }
            speech.onAudioBuffer = { [weak rec] buf in rec?.appendDictationBuffer(buf) }
            speech.onSpeechEnd = { [weak rec] trigger, endTime, voiced, quiet in
                rec?.recordSpeechEnd(trigger: trigger, endUptime: endTime, voicedSec: voiced, quietSec: quiet)
            }
        }
        let lang = speechLanguage
        speech.onPause = { [weak self] text in
            guard let self, self.dictationToken == dToken, self.isOn,
                !self.hearRevision(text, event: .pause), let source = self.streamSource(text, language: lang),
                let command = self.clauseSplitter.commitAtPause(source)
            else { return }
            self.log("Started at the pause: \(command)")
            if self.wakeWordRequired { self.bumpWakeWindow() }
            self.enqueueVoiceCommand(command, spokenAt: ProcessInfo.processInfo.systemUptime, fromDictation: true)
        }
        let cloudKey = (lang == .auto && mode != .local) ? KeyStore.load() : nil
        dictationJob = Task {
            do {
                try await speech.start(
                    autoFinish: autoFinish, quietThreshold: actionSpeed.quietThreshold,
                    language: lang, cloudAPIKey: cloudKey
                ) { [weak owner = self] text, final in
                    guard let self = owner, self.dictationToken == dToken, self.isOn else { return }
                    if let text, !text.isEmpty { self.said = text }
                    if !final, let text {
                        self.recorder.recordPartialTranscript(text)
                        if self.hearRevision(text, event: .partial) { return }
                        if !self.isExecutingCommand { self.prepare(text) }
                        // Real-time incremental clause streaming: dispatch completed safe leading actions
                        // BEFORE the user finishes a long multi-action sentence!
                        if let source = self.streamSource(text, language: lang) {
                            for clause in self.clauseSplitter.consumePartial(source) {
                                self.log("Streamed early: \(clause)")
                                if self.wakeWordRequired { self.bumpWakeWindow() }
                                self.enqueueVoiceCommand(clause, spokenAt: ProcessInfo.processInfo.systemUptime, fromDictation: true)
                            }
                        }
                    }
                    if final {
                        self.dictating = false
                        let clean = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let lowerClean = clean.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
                        if ["stop", "stop glider", "never mind", "nevermind", "cancel", "that's all", "стоп", "отмена"].contains(lowerClean) {
                            self.recorder.abortDictation(reason: "Stopped by voice.")
                            self.stop(reason: "Stopped.")
                            return
                        }
                        let ignoreNoise: Set<String> = [
                            "", "oh", "uh", "um", "ah", "hmm", "hm", "huh", "mm", "mhm", "what", "a", "the",
                        ]
                        // Helper to restart continuous listening quickly (even while commands execute in parallel!).
                        @MainActor func scheduleContinueListening(_ delayMs: Int = 180) {
                            guard self.isOn && self.micOn && self.continuousVoice && self.permissions.mic && self.fixturePID == nil else { return }
                            self.resumeDictation?.cancel()
                            self.resumeDictation = Task { [weak self] in
                                try? await Task.sleep(for: .milliseconds(delayMs))
                                guard !Task.isCancelled, let self, self.isOn, self.mode != .live, self.micOn,
                                    !self.dictating
                                else { return }
                                self.dictate(preserveStatus: true)
                            }
                        }
                        guard !clean.isEmpty, !ignoreNoise.contains(lowerClean) else {
                            if !self.isExecutingCommand {
                                self.recorder.abortDictation(reason: clean.isEmpty ? "No speech recognized." : "Ignored filler noise.")
                            }
                            if self.continuousVoice && self.permissions.mic {
                                scheduleContinueListening(250)
                            } else if !self.isExecutingCommand {
                                self.said = "Didn’t catch that. Try again."
                            }
                            return
                        }
                        if self.fixturePID != nil {
                            self.submit(clean, spokenAt: self.speech.endTime, expectedFocus: initialFocus, fromDictation: true)
                            return
                        }
                        // Wake-word gate when enabled
                        var effective = clean
                        if self.wakeWordRequired {
                            let wake = Self.stripWakeWordIfPresent(clean)
                            let inFollowUp = ProcessInfo.processInfo.systemUptime < self.wakeFollowUpUntil
                            guard wake.matched || inFollowUp else {
                                self.wakeActive = false
                                self.recorder.recordDiagnostic("wake_word_skipped", details: ["heard": clean])
                                self.recorder.abortDictation(reason: "Wake word required (heard: \(clean))")
                                self.said = "Wake word ON — say “Hey Glider” first (or disable in Settings)."
                                scheduleContinueListening(200)
                                return
                            }
                            self.bumpWakeWindow()
                            effective = wake.matched ? wake.command : clean
                            if effective.isEmpty {
                                self.said = "I’m listening — go ahead!"
                                scheduleContinueListening(160)
                                return
                            }
                        }
                        if self.handleCorrection(effective, event: .final, at: self.speech.endTime ?? ProcessInfo.processInfo.systemUptime) {
                            scheduleContinueListening()
                            return
                        }
                        if !self.clauseSplitter.hasStarted,
                            self.steer(effective, spokenAt: self.speech.endTime ?? ProcessInfo.processInfo.systemUptime)
                        {
                            scheduleContinueListening()
                            return
                        }
                        // A spoken correction can revoke a review. Ordinary speech cannot approve it.
                        if self.pending != nil {
                            scheduleContinueListening()
                            return
                        }
                        let answering = self.replyIsAnswer && !self.reply.isEmpty
                        let labels = self.screenSnapshot?.elements.map(\.label) ?? []
                        if !self.joiner.isWaiting, !self.clauseSplitter.hasStarted,
                            VoiceNoise.isStray(effective, visibleLabels: labels, answering: answering)
                        {
                            self.recorder.abortDictation(reason: "Ignored a stray word.")
                            if !self.isExecutingCommand { self.said = "Heard only “\(effective)”, so nothing was done." }
                            scheduleContinueListening()
                            return
                        }
                        let endAt = self.speech.endTime ?? ProcessInfo.processInfo.systemUptime
                        for clause in self.completeClauses(effective) {
                            self.enqueueVoiceCommand(clause, spokenAt: endAt, fromDictation: true)
                        }
                        // Immediately keep listening for follow-up commands while queued actions execute!
                        scheduleContinueListening(180)
                    }
                }
            } catch {
                if dictationToken == dToken {
                    recorder.abortDictation(reason: error.localizedDescription)
                    speech.stop()
                    dictating = false
                    if !isExecutingCommand { said = error.localizedDescription }
                }
            }
        }
    }
    private func hearRevision(_ text: String, event: StreamingCorrection.Event) -> Bool {
        let wake = Self.stripWakeWordIfPresent(text)
        let now = ProcessInfo.processInfo.systemUptime
        guard !wakeWordRequired || wake.matched || now < wakeFollowUpUntil else { return false }
        let allowedEvent: StreamingCorrection.Event = strictConfirmations || pending != nil ? .partial : event
        let handled = handleCorrection(wakeWordRequired ? wake.command : text, event: allowedEvent, at: now)
        if handled && wakeWordRequired && isOn { bumpWakeWindow() }
        return handled
    }

    /// The words that may run before the sentence ends, or nil when nothing may.
    private func streamSource(_ text: String, language: SpeechLanguage) -> String? {
        guard fixturePID == nil, pending == nil, !strictConfirmations, language != .auto, !joiner.isWaiting else { return nil }
        let wake = Self.stripWakeWordIfPresent(text)
        guard !wakeWordRequired || wake.matched || ProcessInfo.processInfo.systemUptime < wakeFollowUpUntil else { return nil }
        let source = wakeWordRequired ? wake.command : text
        guard VisualGoal(ScreenMap.stripConversational(source)) == nil, TaskSteering(source, active: activeInstruction) == nil else { return nil }
        return source
    }
    /// Splits a finished utterance into commands, holding back an ending that a pause cut off.
    private func completeClauses(_ spoken: String) -> [String] {
        joinerTimeout?.cancel()
        if VisualGoal(ScreenMap.stripConversational(spoken)) != nil && !clauseSplitter.hasStarted {
            joiner.reset()
            return [spoken]
        }
        let now = ProcessInfo.processInfo.systemUptime
        var clauses: [String]
        if clauseSplitter.hasStarted {
            joiner.reset()
            clauses = clauseSplitter.finish(spoken)
            guard let last = clauses.last, case .waitForMore(let held) = joiner.hear(last, at: now) else { return clauses }
            clauses.removeLast()
            waitForRest(of: held)
            return clauses
        }
        switch joiner.hear(spoken, at: now) {
        case .run(let whole):
            if whole != spoken { log("Joined: \(whole)") }
            return StreamingClauseSplitter.splitChainedFinal(whole)
        case .waitForMore(let held):
            waitForRest(of: held)
            return []
        }
    }
    private func waitForRest(of held: String) {
        recorder.recordDiagnostic("waiting_for_rest", details: ["words": held.split(separator: " ").count])
        if !isExecutingCommand { said = "“\(held)…” Go on." }
        joinerTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(UtteranceJoiner.patience + 0.05))
            guard !Task.isCancelled, let self, let dropped = self.joiner.expire(at: ProcessInfo.processInfo.systemUptime) else { return }
            if !self.isExecutingCommand { self.said = "I only heard “\(dropped)…”. Say the whole thing again." }
        }
    }
    private func warmScreenSnapshot(focus: Focus?) {
        warmScreenTask?.cancel()
        warmScreenTask = Task { @MainActor [weak self] in
            guard let self, self.permissions.screen, self.fixturePID == nil else { return }
            @MainActor func captureOnce() async {
                guard !Task.isCancelled, self.isOn, self.dictating else { return }
                let curFocus = Focus() ?? focus
                let capturedAt = ProcessInfo.processInfo.systemUptime
                guard let frame = try? await self.capturer.capture() else { return }
                guard !Task.isCancelled, self.dictating else { return }
                let axItems: [Candidate]
                if let curFocus, self.permissions.control, let idx = try? await self.windowIndex.read(curFocus) {
                    axItems = idx.items
                } else {
                    axItems = []
                }
                guard !Task.isCancelled, self.dictating else { return }
                let ocrItems = (try? await Task.detached(priority: .utility) {
                    try LocalVision.readFast(frame)
                }.value) ?? []
                guard !Task.isCancelled else { return }
                let elements = ScreenMap.build(ax: axItems, ocr: ocrItems)
                self.screenSnapshot = ScreenSnapshot(
                    capturedAt: capturedAt,
                    origin: curFocus,
                    frame: frame,
                    fingerprint: frame.fingerprint(around: nil),
                    elements: elements)
            }
            await captureOnce()
            // Keep screen text warm during longer spoken commands (4-8s).
            for pauseMs in [1500, 1700, 2000] {
                try? await Task.sleep(for: .milliseconds(pauseMs))
                guard !Task.isCancelled, self.isOn, self.dictating else { return }
                await captureOnce()
            }
        }
    }
    func send(text: String) {
        if mode != .live {
            var typed = StreamingCorrection()
            switch typed.update(text, active: activeInstruction, event: .final) {
            case .replace(let replacement):
                if !isOn { start(listen: false) }
                let parent = returnTo
                interruptCurrent(spokenAt: nil)
                runReplacement(replacement, spokenAt: nil, parent: parent)
                return
            case .cancel:
                if isOn { interruptCurrent(spokenAt: nil); said = "Waiting for a new instruction." }
                return
            case .stop: stop(reason: "Stopped."); return
            default: break
            }
        }
        if steer(text) { return }
        if VisualGoal(ScreenMap.stripConversational(text)) != nil { return submit(text) }
        // Typed commands may hold several steps too: "open Safari, open YouTube, play the match highlights".
        let steps = mode != .live && (fixturePID == nil || text.lowercased().hasPrefix("wait for ")) ? StreamingClauseSplitter.splitChainedFinal(text) : []
        guard steps.count > 1 else { return submit(text) }
        submit(steps[0])
        guard isExecutingCommand else { return }
        commandQueue += steps.dropFirst().map { QueuedCommand(text: $0, spokenAt: nil, fromDictation: false) }
        queuedCount = commandQueue.count
    }
    private func submit(
        _ text: String, spokenAt: TimeInterval? = nil, expectedFocus: Focus? = nil,
        fromDictation: Bool = false, preserveDictation: Bool = false, parent: UUID? = nil,
        checkpoint: VisualCheckpoint? = nil
    ) {
        let rawTrimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var t = fixturePID == nil ? ScreenMap.stripConversational(rawTrimmed) : rawTrimmed
        guard !t.isEmpty, !demoRunning else { return }
        if fixturePID == nil {
            let bare = t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            if ["continue", "keep going", "go on", "resume", "finish it", "finish that"].contains(bare),
                let prev = lastCommandContext, ProcessInfo.processInfo.systemUptime - prev.at < 45
            {
                let doneSummary = prev.steps.isEmpty ? "none" : prev.steps.joined(separator: "; ")
                t = "\(prev.command) (Already completed: \(doneSummary). Finish the remaining steps now!)"
            } else {
                currentCommandText = t
                currentCommandSteps = []
            }
        }
        if mode == .live, VisualGoal(t) != nil {
            said = "Switch to Smart in Settings for sustained visual tasks."
            return
        }
        if mode == .live, isOn, phase != .listening && phase != .connecting { stop() }
        if !isOn { start(listen: false) }
        guard isOn else { return }
        if mode == .live, Planner.field(t) != nil || Planner.chain(t) != nil || Shortcut(t) != nil || DirectIntent(t) != nil || NaturalIntent(t) != nil {
            said = "Switch to Smart mode in Settings to run local commands."
            return
        }
        listedControls = []
        let prepared = preview
        cancelWork(
            keepPreparedDisplay: warmingDisplay && prepared?.intent == QuickIntent(t) && prepared?.intent.visual == true,
            stopDictation: !preserveDictation)
        isExecutingCommand = true
        returnTo = parent
        activeInstruction = rawTrimmed
        instructionFocus = expectedFocus ?? Focus()
        begin()
        speechEnded = spokenAt
        recorder.beginSubmission(
            text: t, mode: mode.rawValue, focusBundle: instructionFocus?.bundle ?? "unknown",
            spokenAt: spokenAt, fromDictation: fromDictation)
        if mode == .live {
            liveTyped = t
            if ready { liveRequest() }
            return
        }
        if !permissions.control { refreshPermissions() }
        let token = turn.epoch
        job = Task {
            do {
                let result = try await route(t, rawText: rawTrimmed, token, prepared, expectedFocus, checkpoint)
                try check(token)
                finish(result)
            } catch {
                guard turn.accepts(token) else { return }
                if error is URLError || error is Router.Failure { dollars = nil }
                let reason =
                    error is CancellationError ? "Stopped. The target changed." : error.localizedDescription
                finish(
                    completed > 0 ? "Completed \(completed) steps. \(reason)" : reason,
                    error: error is CancellationError ? nil : error.localizedDescription,
                    cancelled: error is CancellationError)
            }
        }
    }

    private func route(_ text: String, rawText: String = "", _ token: UInt64, _ prepared: Preparation?, _ expectedFocus: Focus?, _ checkpoint: VisualCheckpoint?) async throws
        -> String
    {
        try check(token)
        let rawOrText = rawText.isEmpty ? text : rawText
        let focus = Focus()
        if let fixturePID {
            guard let focus, focus.pid == fixturePID, mode == .local else { throw CancellationError() }
        }
        guard expectedFocus?.valid() != false else { throw CancellationError() }
        if fixturePID == nil, let goal = VisualGoal(text) {
            return try await pursue(goal, focus: focus, token: token, saved: checkpoint)
        }
        // Voice-controlled reply card dismissal & live redesign ("make your output a little bit bigger and in different color").
        if fixturePID == nil,
            let styleAction = ReplyStyleCommand.parse(rawOrText, current: replyStyle, hasVisibleReply: replyIsAnswer && !reply.isEmpty)
        {
            switch styleAction {
            case .dismiss:
                recorder.recordRoute("reply_style", detail: "Dismiss")
                dismissReply()
                return "Dismissed."
            case .reset:
                recorder.recordRoute("reply_style", detail: "Reset")
                replyStyle = .default
                if !replyIsAnswer || reply.isEmpty {
                    lastTurnWasAnswer = true
                    return "Reset reply card to default style."
                }
                return "Reply style reset."
            case .apply(let next):
                recorder.recordRoute("reply_style", detail: "Local redesign")
                replyStyle = next
                if !replyIsAnswer || reply.isEmpty {
                    lastTurnWasAnswer = true
                    return "Updated reply style — how does this look?"
                }
                return "Updated reply style."
            case .aiRedesign(let req):
                if let cfg = activeRouterConfig() {
                    recorder.recordRoute("reply_style_ai", detail: SessionRedactor.sanitize(req))
                    phase = .thinking
                    let styled = try await timed("Style reply", token) {
                        try await Router.styleReply(cfg, request: req, current: replyStyle)
                    }
                    try check(token)
                    times.mark(.reply)
                    bill(styled.dollars)
                    replyStyle = styled.style
                    if !replyIsAnswer || reply.isEmpty {
                        lastTurnWasAnswer = true
                        return "Redesigned reply style — how does this look?"
                    }
                    return "Redesigned reply style."
                }
            }
        }
        // Guide Mode: visually coach the user with circles/boxes/arrows and steps — NEVER clicks or types.
        if fixturePID == nil, executionMode == .guide {
            return try await runGuideMode(rawOrText, focus: focus, token: token)
        }
        if let wait = ControlWait(rawOrText) {
            return try await waitForControl(wait, in: focus, token)
        }
        // Smart live-translating dictation & inline actions when an editable non-password field is focused
        // (e.g. "type I'm testing Glider, now continue in Russian how are you, now continue in Arabic see you tomorrow").
        if fixturePID == nil, !strictConfirmations, !executionMode.isReadOnly, permissions.control, let focus {
            let now = ProcessInfo.processInfo.systemUptime
            let recentlyTypedHere = dictationTargetPID == focus.pid && (now - dictationUpdatedAt) < 90
            let activeLang = recentlyTypedHere ? dictationTargetLanguage : nil
            let isEditable = AX.isEditableFocusedElement(pid: focus.pid) || recentlyTypedHere
            if isEditable, let directive = DictationComposer.parseFocused(text, activeLanguage: activeLang) {
                if let result = try await runFocusedDictation(directive, focus: focus, token: token) {
                    return result
                }
            }
            // Instant 0-ms local typing when a plain text field is focused and there are no inline translation/edit directives.
            if AX.isEditableFocusedElement(pid: focus.pid), let directType = DirectTyping(text) {
                recorder.recordRoute("local_type", detail: "Type “\(SessionRedactor.sanitize(directType.text))”")
                phase = .acting
                times.mark(.dispatch)
                let isChat = DictationComposer.isChatApp(bundleID: focus.bundle)
                let typing = timeline.start("Type text")
                try await hands.type(directType.text, shiftReturnForNewline: isChat) { [weak self] in
                    guard let self, self.turn.accepts(token), !Task.isCancelled else { return false }
                    if let cur = AX.focusedElement(),
                        AX.text(cur, "AXSubrole") == "AXSecureTextField" || AX.text(cur, "AXRole") == "AXSecureTextField"
                    {
                        return false
                    }
                    return NSWorkspace.shared.frontmostApplication?.processIdentifier == focus.pid
                }
                timeline.end(typing, .finished)
                if directType.submit {
                    try await Task.sleep(for: .milliseconds(35))
                    try check(token)
                    hands.press(KeyCombo(keyCode: 36))
                    dictationTargetLanguage = nil
                    dictationLastTyped = ""
                } else {
                    dictationTargetPID = focus.pid
                    dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
                    dictationLastTyped = String((dictationLastTyped + directType.text).suffix(600))
                }
                times.mark(.verified)
                completed += 1
                return directType.submit ? "Typed and sent." : "Typed “\(directType.text)”."
            }
        }
        if fixturePID == nil, let intent = NaturalIntent(text) {
            if executionMode == .dryRun {
                recorder.recordRoute("dry_run_natural", detail: "\(intent)")
                if let pt = focus?.bounds.map({ CGPoint(x: $0.midX, y: $0.midY) }) {
                    overlay.previewAction(at: pt, label: text)
                }
                return "Dry run: would run “\(text)”."
            }
            if !privateModeBundleID.isEmpty, case .openApp(let name, _) = intent,
                name.caseInsensitiveCompare(privateModeAppName) != .orderedSame
            {
                return "Private mode is locked to \(privateModeAppName). Turn off Private mode in Settings to switch apps."
            }
            // If an ambiguous name like "Messages" or "Settings" is visible on the active screen
            // (e.g. left sidebar/navbar in Safari/Chrome/web apps), click the on-screen item instead of launching a separate Mac app.
            if let uiLabel = intent.screenFirstLabel, permissions.screen {
                if let snap = try? await currentScreenSnapshot(focus: focus, axSeed: [], token: token),
                    let hit = ScreenMap.matchLocal(command: "click \(uiLabel)", in: snap.elements)
                {
                    recorder.recordRoute("local_screenmap_ui_first", detail: hit.label)
                    let px = snap.frame.mapping.toImage(screenX: hit.rect.midX, screenY: hit.rect.midY)
                    let action = AgentAction.click(x: floor(px.x), y: floor(px.y), button: .left, count: 1)
                    let effect = try await physical(
                        ParsedCall(action: action, modelSaysRisky: strictConfirmations, intent: "Click \(hit.label)"),
                        snap.frame, focus, fullScreen: true, token)
                    return effect.observe ? "Clicked \(hit.label)." : effect.message
                }
            }
            recorder.recordRoute("natural", detail: "\(intent)")
            let snapshot = screenSnapshot
            screenSnapshot = nil
            if let message = try await attempt(intent, focus, token) { return message }
            try check(token)
            screenSnapshot = snapshot
        }
        if fixturePID == nil, let runningApp = matchRunningApp(for: text) {
            let appName = runningApp.localizedName ?? "App"
            if executionMode == .dryRun {
                return "Dry run: would switch to \(appName)."
            }
            if !privateModeBundleID.isEmpty,
                runningApp.bundleIdentifier?.caseInsensitiveCompare(privateModeBundleID) != .orderedSame
            {
                return "Private mode is locked to \(privateModeAppName). Turn off Private mode to switch apps."
            }
            let explicitSwitch = text.lowercased().hasPrefix("switch ") || text.lowercased().hasPrefix("go back to ") || text.lowercased().hasSuffix(" app")
            if !explicitSwitch && permissions.screen,
                let snap = try? await currentScreenSnapshot(focus: focus, axSeed: [], token: token),
                let hit = ScreenMap.matchLocal(command: "click \(appName)", in: snap.elements)
            {
                recorder.recordRoute("local_screenmap_ui_first", detail: hit.label)
                let px = snap.frame.mapping.toImage(screenX: hit.rect.midX, screenY: hit.rect.midY)
                let action = AgentAction.click(x: floor(px.x), y: floor(px.y), button: .left, count: 1)
                let effect = try await physical(
                    ParsedCall(action: action, modelSaysRisky: strictConfirmations, intent: "Click \(hit.label)"),
                    snap.frame, focus, fullScreen: true, token)
                return effect.observe ? "Clicked \(hit.label)." : effect.message
            }
            recorder.recordRoute("natural_running_app", detail: appName)
            return try await natural(.openApp(appName, preferScreen: false), focus, token)
        }
        if let action = DirectIntent(text) {
            guard fixturePID == nil else {throw CancellationError()}
            if executionMode == .dryRun { return "Dry run: would run “\(text)”." }
            recorder.recordRoute("direct", detail: "\(action)")
            return try await direct(action,focus,token)
        }
        if let action = Shortcut(text) {
            guard fixturePID == nil else { throw CancellationError() }
            if executionMode == .dryRun { return "Dry run: would open shortcut for “\(text)”." }
            recorder.recordRoute("shortcut", detail: "\(action)")
            return try await shortcut(action, focus, token)
        }
        // Direct Q&A ("Hey Glider, can you help me find the solution for 35×10?", "Explain ...", "What did you just do?")
        if fixturePID == nil, let chatQ = ChatQuestionDetector.detect(rawOrText) {
            guard let cfg = activeRouterConfig() else {
                lastTurnWasAnswer = true
                return "Choose a provider (OpenAI, Claude, Gemini, OpenRouter, or local Ollama) in Settings so I can answer questions."
            }
            let pageText: String? = (chatQ.needsScreenContext && permissions.control)
                ? focus.map { AX.visiblePageText(pid: $0.pid, maxChars: 2800) }
                : nil
            // If the user asked about the current screen and AX gave readable text (or no screen context is needed),
            // answer directly with zero screenshot delay!
            if !chatQ.needsScreenContext || (pageText?.count ?? 0) >= 20 {
                recorder.recordRoute("chat_qa", detail: "\(cfg.provider.rawValue) · \(chatQ.needsScreenContext ? "with page text" : "direct")")
                phase = .thinking
                let qa = try await timed("Model answer", token) {
                    try await Router.answerQuestion(
                        cfg, question: chatQ.query, recentTurns: recentConversationLines(cfg, focus),
                        pageText: pageText, appBundle: focus?.bundle, appNotes: activeAppNotesPrompt(for: focus))
                }
                try check(token)
                times.mark(.reply)
                bill(qa.dollars)
                lastTurnWasAnswer = true
                completed += 1
                times.mark(.verified)
                return qa.answer
            }
        }
        if text.localizedCaseInsensitiveContains("turn "), let correction = ToggleCorrection(text) {
            guard let focus, permissions.control else { return "I need a visible switch to apply that correction." }
            let index = try await windowIndex.read(focus, force: true)
            try check(token)
            guard focus.valid(), index.complete, let revised = correction.resolve(index.items) else {
                return "I couldn’t verify the corrected switch. Please repeat the final command."
            }
            recorder.recordRoute("local_correction")
            return try await resolve([.control(revised)], focus: focus, token: token, index: index, allowModel: false)
                ?? "The corrected switch is no longer available."
        }
        let rawChain = Planner.chain(text)
        let cloudReady = fixturePID == nil && mode == .budget && activeRouterConfig() != nil
        let chain: [PlanStep]? = (rawChain?.isEmpty == true && cloudReady && !text.lowercased().hasPrefix("fill fields "))
            ? nil : rawChain
        if let focus, chain == nil, let command = Planner.field(text) {
            recorder.recordRoute("window_action", detail: "\(command)")
            return try await windowAction(command, focus, token)
        }
        if listing?.focus.valid() == false { clearListing() }
        let single = Planner.canonical(text)
        let req = Request(single)
        var evidence = focus.flatMap { prepared?.current(QuickIntent(text), $0) == true ? prepared : nil }
        var index = ControlIndex()
        if let chain {
            guard let focus, !chain.isEmpty, permissions.control else {
                return "Use up to five distinct switches or fields. Put a replacement last."
            }
            recorder.recordRoute("chain", detail: "\(chain.count) steps")
            index = try await windowIndex.read(focus, force: true)
            try check(token)
            times.mark(.controls)
            let hasEdit = chain.contains { $0.kind == "edit" }
            return try await resolve(chain, focus: focus, token: token, index: index, allowModel: !hasEdit)
                ?? "Couldn’t match all steps. Nothing changed."
        }
        if let focus, permissions.control, let req {
            index = try await windowIndex.read(focus)
            try check(token)
            guard focus.valid() else { throw CancellationError() }
            let currentItems = index.items
            if evidence?.items != currentItems { evidence = nil }
            let found = evidence?.matches ?? req.matches(currentItems)
            if found.isEmpty || (found.count == 1 && !index.controls[found[0]].valid(in: focus)) {
                index = try await recover("Rescan controls", token: token) {
                    try await windowIndex.read(focus, force: true)
                }
                try check(token)
                if evidence?.items != index.items {evidence = nil}
            }
            usedPreparation = evidence != nil
            if usedPreparation { recorder.recordPreparationUsed(ocrReused: false) }
            times.mark(.controls)
            let allowCloudAX = fixturePID != nil || strictConfirmations || !permissions.screen
            if let message = try await resolve(
                [.control(single)], focus: focus, token: token, index: index, allowModel: true,
                allowCloudModel: allowCloudAX, prepared: evidence)
            {
                return message
            }
            if req.role == .field || req.role == .toggle {
                return "No reliable match. Check the control name or list controls."
            }
        }
        // Prefer a fresh, exact map hit over running OCR again on a second image.
        if fixturePID == nil, permissions.screen, let focus, let snap = screenSnapshot,
           snap.isFresh(for: focus), req?.role == nil, req?.verb != .point,
           let hit = ScreenMap.matchLocal(command: text, in: snap.elements),
           focus.hit(CGPoint(x: hit.rect.midX, y: hit.rect.midY)) != nil {
            usedPreparation = true
            recorder.recordPreparationUsed(ocrReused: true)
            recorder.recordRoute("prepared_screenmap", detail: hit.label)
            times.mark(.frame)
            let px = snap.frame.mapping.toImage(screenX: hit.rect.midX, screenY: hit.rect.midY)
            let action = AgentAction.click(x: floor(px.x), y: floor(px.y), button: .left, count: 1)
            return try await physical(
                ParsedCall(action: action, modelSaysRisky: strictConfirmations, intent: "Click \(hit.label)"),
                snap.frame, focus, fullScreen: true, token
            ).message
        }
        var current: Frame?
        let useVision = permissions.screen && fixturePID == nil && focus != nil && req != nil && req?.role != .toggle && req?.role != .field
        if useVision && !visionReady {
            for _ in 0..<12 where !visionReady { try await Task.sleep(for: .milliseconds(20)) }
            try check(token)
        }
        if useVision, visionReady, let req, let focus {
            let frame = try await captureForObservation(token: token).crop(focus.bounds)
            current = frame
            try check(token)
            times.mark(.frame)
            guard focus.valid() else { throw CancellationError() }
            let items:[Candidate]
            if let reused = evidence?.ocr?.verified(frame) {
                items = reused
                recorder.recordPreparationUsed(ocrReused: true)
                log("Reused unchanged local text")
            } else {
                items = try await Task.detached { try LocalVision.read(frame) }.value
            }
            try check(token)
            if req.matches(items, ocr: true).count > 1 {
                recorder.recordRoute("local_ocr", detail: "ambiguous")
                return "Several labels match. Specify which one."
            }
            if let i = req.ocrIndex(items) {
                recorder.recordRoute("local_ocr", detail: items[i].label)
                let hint = items[i]
                if req.verb == .point {
                    guard focus.valid() else { throw CancellationError() }
                    times.mark(.dispatch)
                    overlay.pointAt(hint.center, label: hint.label)
                    return "Found \(hint.label) with Vision."
                }
                if let hit = focus.hit(hint.center) {
                    let related = index.controls.filter {
                        AX.owns($0.node, hit) && $0.item.rect.contains(hint.center)
                    }
                    if related.count == 1, let c = related.first, req.role == nil || req.role == c.item.role {
                        return try await native(c, req, focus, token, suggested: strictConfirmations)
                    }
                    let px = frame.mapping.toImage(screenX: hint.center.x, screenY: hint.center.y)
                    let action = AgentAction.click(x: floor(px.x), y: floor(px.y), button: .left, count: 1)
                    return try await physical(
                        ParsedCall(
                            action: action, modelSaysRisky: strictConfirmations,
                            intent: strictConfirmations ? "OCR match: \(hint.label)" : "Click \(hint.label)"),
                        frame, focus, fullScreen: false, token
                    ).message
                }
            }
        }
        try check(token)
        if fixturePID != nil {
            guard focus?.valid() == true else { throw CancellationError() }
        }
        // Local screen map, then a bounded list of labels for Smart mode.
        var warmSnap: ScreenSnapshot?
        if fixturePID == nil && permissions.screen {
            warmSnap = try await currentScreenSnapshot(focus: focus, axSeed: index.items, token: token)
            try check(token)
            if let snap = warmSnap, let hit = ScreenMap.matchLocal(command: text, in: snap.elements) {
                recorder.recordRoute("local_screenmap", detail: hit.label)
                let px = snap.frame.mapping.toImage(screenX: hit.rect.midX, screenY: hit.rect.midY)
                let action = AgentAction.click(x: floor(px.x), y: floor(px.y), button: .left, count: 1)
                return try await physical(
                    ParsedCall(action: action, modelSaysRisky: strictConfirmations, intent: "Click \(hit.label)"),
                    snap.frame, focus, fullScreen: true, token
                ).message
            }
        }
        let routerConfig = mode == .budget ? activeRouterConfig() : nil
        if routerConfig == nil && useVision && !visionReady {
            return "Text recognition is warming up. Try again in a second."
        }
        if routerConfig == nil && !permissions.screen {
            return "Turn on Screen Recording in Settings to see the screen."
        }
        guard let routerConfig else {
            return mode == .local
                ? "Couldn’t find that on screen locally. Try an app, website, or button name."
                : "Configure an AI provider (OpenAI, Claude, Gemini, OpenRouter, or local Ollama) in Settings for multi-step screen tasks."
        }
        guard permissions.screen else { return "Turn on Screen Recording in Settings to see the screen." }
        let preferScreenshot = Self.needsVisualScreenshot(for: text)
        if fixturePID == nil, !strictConfirmations, !preferDetail, !preferScreenshot, let snap = warmSnap,
            snap.elements.count >= 4 || !runningAppNames().isEmpty
        {
            if let reply = try await screenMapLoop(routerConfig, text, snap, focus, token) {
                return reply
            }
            // An uncertain prior dispatch must not be replayed through another route.
            guard times.offsets[.dispatch] == nil else {
                throw CaptureError.failed("The plan changed after input. Check the last step before continuing.")
            }
            guard focus?.valid() != false else { throw CancellationError() }
            let nextFocus = Focus()
            let full = shouldUseFullScreen(for: text, focus: nextFocus)
            let fresh = try await recover("Switch to visual analysis", token: token) {
                let captured = try await capturer.capture(fresh: true)
                guard nextFocus?.valid() != false else { throw CancellationError() }
                return full ? captured : try captured.crop(nextFocus?.bounds)
            }
            return try await visual(routerConfig, text, fresh, nextFocus, fullScreen: full,
                                    done: currentCommandSteps, token)
        }
        let fullScreen = shouldUseFullScreen(for: text, focus: focus)
        let frame: Frame
        if !fullScreen, let current {
            frame = current
        } else if fullScreen, let snap = warmSnap, snap.isFresh(for: focus) {
            frame = snap.frame
        } else {
            let captured = try await captureForObservation(token: token)
            frame = fullScreen ? captured : try captured.crop(focus?.bounds)
        }
        return try await visual(
            routerConfig, text, frame, focus, fullScreen: fullScreen, done: currentCommandSteps, token)
    }

    func currentScreenSnapshot(focus: Focus?, axSeed: [Candidate], token: UInt64) async throws -> ScreenSnapshot {
        if let snap = screenSnapshot, snap.isFresh(for: focus), !snap.elements.isEmpty {
            usedPreparation = true
            recorder.recordPreparationUsed(ocrReused: true)
            times.mark(.frame)
            return snap
        }
        let capturedAt = ProcessInfo.processInfo.systemUptime
        let frame = try await captureForObservation(token: token)
        try check(token)
        times.mark(.frame)
        // Pixel-verified fast reuse: skip expensive OCR when live pixels match the warmed snapshot.
        if let snap = screenSnapshot, snap.matchesPixels(of: frame, for: focus) {
            usedPreparation = true
            recorder.recordPreparationUsed(ocrReused: true)
            let refreshed = ScreenSnapshot(
                capturedAt: capturedAt,
                origin: focus,
                frame: frame,
                fingerprint: snap.fingerprint,
                elements: snap.elements)
            screenSnapshot = refreshed
            return refreshed
        }
        let axItems: [Candidate]
        if !axSeed.isEmpty {
            axItems = axSeed
        } else if let focus, permissions.control, let idx = try? await windowIndex.read(focus) {
            axItems = idx.items
        } else {
            axItems = []
        }
        let ocrItems = (try? await Task.detached(priority: .userInitiated) {
            try LocalVision.readFast(frame)
        }.value) ?? []
        try check(token)
        let elements = ScreenMap.build(ax: axItems, ocr: ocrItems)
        let snap = ScreenSnapshot(
            capturedAt: capturedAt,
            origin: focus,
            frame: frame,
            fingerprint: frame.fingerprint(around: nil),
            elements: elements)
        screenSnapshot = snap
        return snap
    }

    private enum ScreenMapAction {
        case physical(ParsedCall, label: String, screenPoint: CGPoint?)
        case native(NaturalIntent, label: String)
        case readPage
        case answer(String)
    }

    private struct ParsedScreenMapStep {
        let action: ScreenMapAction
        let done: Bool
    }

    private func runFocusedDictation(
        _ directive: DictationDirective, focus: Focus, token: UInt64
    ) async throws -> String? {
        try await timed("Dictation", token) {
            try await performRunFocusedDictation(directive, focus: focus, token: token)
        }
    }

    private func performRunFocusedDictation(
        _ directive: DictationDirective, focus: Focus, token: UInt64
    ) async throws -> String? {
        let isChat = DictationComposer.isChatApp(bundleID: focus.bundle)
        let typingValid: () -> Bool = { [weak self] in
            guard let self, self.turn.accepts(token), !Task.isCancelled else { return false }
            if let cur = AX.focusedElement(),
                AX.text(cur, "AXSubrole") == "AXSecureTextField" || AX.text(cur, "AXRole") == "AXSecureTextField"
            {
                return false
            }
            return NSWorkspace.shared.frontmostApplication?.processIdentifier == focus.pid
        }
        switch directive {
        case .setLanguage(let lang):
            dictationTargetLanguage = lang
            dictationTargetPID = focus.pid
            dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
            recorder.recordRoute("dictation_lang", detail: lang ?? "English")
            return lang != nil
                ? "Continuing in \(lang!) — speak what you want to write."
                : "Back to English."
        case .send:
            guard typingValid() else { return nil }
            recorder.recordRoute("dictation_action", detail: "Send")
            phase = .acting
            times.mark(.dispatch)
            hands.press(KeyCombo(keyCode: 36))
            dictationTargetLanguage = nil
            dictationLastTyped = ""
            times.mark(.verified)
            completed += 1
            return "Sent."
        case .newLine:
            guard typingValid() else { return nil }
            recorder.recordRoute("dictation_action", detail: "New line")
            phase = .acting
            times.mark(.dispatch)
            hands.press(KeyCombo(keyCode: 36, shift: isChat))
            dictationTargetPID = focus.pid
            dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
            dictationLastTyped = String((dictationLastTyped + "\n").suffix(600))
            times.mark(.verified)
            completed += 1
            return "New line."
        case .deleteLastWord:
            guard typingValid() else { return nil }
            recorder.recordRoute("dictation_action", detail: "Delete last word")
            phase = .acting
            times.mark(.dispatch)
            hands.press(KeyCombo(keyCode: 51, option: true))
            dictationTargetPID = focus.pid
            dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
            times.mark(.verified)
            completed += 1
            return "Deleted last word."
        case .clearField:
            guard typingValid() else { return nil }
            recorder.recordRoute("dictation_action", detail: "Clear text")
            phase = .acting
            times.mark(.dispatch)
            hands.press(KeyCombo(keyCode: 0, command: true))
            try await Task.sleep(for: .milliseconds(25))
            try check(token)
            hands.press(KeyCombo(keyCode: 51))
            dictationLastTyped = ""
            dictationTargetPID = focus.pid
            dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
            times.mark(.verified)
            completed += 1
            return "Cleared text."
        case .compose(let instruction, let preferredLanguage):
            guard let cfg = activeRouterConfig() else {
                return "Configure an AI provider in Settings for live translation while typing."
            }
            phase = .thinking
            let axText = AX.focusedEditableText(pid: focus.pid)
            let existing = axText ?? (dictationTargetPID == focus.pid ? dictationLastTyped : nil)
            recorder.recordRoute("live_dictation", detail: preferredLanguage ?? "inline")
            let composed = try await timed("Compose text", token) {
                try await Router.composeDictation(
                    cfg, instruction: instruction, existingText: existing,
                    activeLanguage: preferredLanguage ?? dictationTargetLanguage,
                    appBundle: focus.bundle, recentTurns: [])
            }
            try check(token)
            times.mark(.reply)
            bill(composed.dollars)

            phase = .acting
            times.mark(.dispatch)
            var typedSnippets: [String] = []
            var didSend = false
            for step in composed.plan.steps {
                try check(token)
                switch step {
                case .insert(let chunk):
                    try await hands.type(chunk, shiftReturnForNewline: isChat, valid: typingValid)
                    typedSnippets.append(chunk)
                    dictationLastTyped = String((dictationLastTyped + chunk).suffix(600))
                case .replaceAll(let full):
                    guard typingValid() else { throw CancellationError() }
                    hands.press(KeyCombo(keyCode: 0, command: true))
                    try await Task.sleep(for: .milliseconds(30))
                    try check(token)
                    hands.press(KeyCombo(keyCode: 51))
                    try await Task.sleep(for: .milliseconds(25))
                    try await hands.type(full, shiftReturnForNewline: isChat, valid: typingValid)
                    typedSnippets = [full]
                    dictationLastTyped = String(full.suffix(600))
                case .newLine:
                    guard typingValid() else { throw CancellationError() }
                    hands.press(KeyCombo(keyCode: 36, shift: isChat))
                    try await Task.sleep(for: .milliseconds(15))
                    dictationLastTyped = String((dictationLastTyped + "\n").suffix(600))
                case .deleteLastWord:
                    guard typingValid() else { throw CancellationError() }
                    hands.press(KeyCombo(keyCode: 51, option: true))
                    try await Task.sleep(for: .milliseconds(15))
                case .clearAll:
                    guard typingValid() else { throw CancellationError() }
                    hands.press(KeyCombo(keyCode: 0, command: true))
                    try await Task.sleep(for: .milliseconds(25))
                    hands.press(KeyCombo(keyCode: 51))
                    dictationLastTyped = ""
                case .send:
                    try await Task.sleep(for: .milliseconds(35))
                    try check(token)
                    guard typingValid() else { throw CancellationError() }
                    hands.press(KeyCombo(keyCode: 36))
                    didSend = true
                }
            }
            if didSend {
                dictationTargetLanguage = nil
                dictationLastTyped = ""
            } else {
                dictationTargetLanguage = composed.plan.activeLanguage
                dictationTargetPID = focus.pid
                dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
            }
            times.mark(.verified)
            completed += 1
            let preview = typedSnippets.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if didSend {
                return preview.isEmpty ? "Sent." : "Typed & sent: “\(String(preview.prefix(80)))”"
            }
            if let lang = composed.plan.activeLanguage, !preview.isEmpty {
                return "Typed (\(lang)): “\(String(preview.prefix(90)))”"
            }
            return preview.isEmpty ? "Done." : "Typed “\(String(preview.prefix(90)))”"
        }
    }

    /// True when the user describes a visual appearance or grid position (e.g. "green car", "third video", "middle")
    /// that text-only OCR labels cannot see reliably, so Glider should jump straight to screenshot vision.
    private static func needsVisualScreenshot(for text: String) -> Bool {
        let lower = " " + text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!")) + " "
        let visualPhrases = [
            " first video", " second video", " third video", " fourth video", " fifth video",
            " in the middle", " on the left", " on the right", " top left", " top right",
            " bottom left", " bottom right", " thumbnail", " icon",
            " green ", " blue ", " red ", " yellow ", " orange ", " purple ", " pink ", " white ", " black ", " silver ", " gold ",
        ]
        return visualPhrases.contains(where: { lower.contains($0) })
    }

    private func runningAppNames() -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        let myPID = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated && app.processIdentifier != myPID {
            if let name = app.localizedName, !name.isEmpty, seen.insert(name).inserted {
                names.append(name)
            }
        }
        return Array(names.prefix(16))
    }

    private func shouldIncludeWholeDisplay(for text: String, focus: Focus?) -> Bool {
        guard let focus, let bounds = focus.bounds else { return true }
        let displayArea = max(1, focus.displayBounds.width * focus.displayBounds.height)
        let windowArea = bounds.width * bounds.height
        // In split view or multi-window layouts, keep visible sibling apps in the shortlist.
        if (windowArea / displayArea) < 0.85 { return true }
        return shouldUseFullScreen(for: text, focus: focus)
    }

    private func parseScreenMapCall(
        name: String, args: String, elements: [ScreenElement], frame: Frame
    ) -> ParsedScreenMapStep? {
        guard let data = args.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let risky = (obj["needs_confirmation"] as? Bool) ?? false
        let done = (obj["done"] as? Bool) ?? false
        let intent = (obj["intent"] as? String) ?? ""
        switch name {
        case "open_app":
            guard let rawName = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !rawName.isEmpty
            else { return nil }
            let resolved = NaturalIntent.resolveAppAlias(rawName) ?? rawName
            return ParsedScreenMapStep(
                action: .native(.openApp(resolved, preferScreen: false), label: "Open \(resolved)"),
                done: done)
        case "open_url":
            guard let rawURL = (obj["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                let url = URL(string: rawURL),
                url.scheme == "https", url.user == nil, url.password == nil, let host = url.host,
                host.contains(".")
            else { return nil }
            return ParsedScreenMapStep(
                action: .native(.openURL(url, label: host), label: "Open \(host)"),
                done: done)
        case "web_search", "play_video", "browser", "media":
            guard let native = ModelTools.intent(name, obj) else { return nil }
            let detail = (obj["query"] as? String) ?? (obj["tab"] as? String) ?? (obj["action"] as? String) ?? ""
            return ParsedScreenMapStep(action: .native(native, label: "\(name.replacingOccurrences(of: "_", with: " ")) \(detail)"), done: done)
        case "arrange_windows":
            guard let layoutRaw = (obj["layout"] as? String)?.lowercased() else { return nil }
            func cleanApp(_ key: String) -> String? {
                guard let s = (obj[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
                    return nil
                }
                return NaturalIntent.resolveAppAlias(s) ?? s
            }
            let layout: NaturalIntent.WindowLayout
            let label: String
            switch layoutRaw {
            case "split":
                let l = cleanApp("left_app")
                let r = cleanApp("right_app")
                layout = .split(left: l, right: r)
                label = "Split view"
            case "swap":
                layout = .swapSides
                label = "Swap sides"
            case "left": layout = .tile(.left, app: cleanApp("app")); label = "Tile left"
            case "right": layout = .tile(.right, app: cleanApp("app")); label = "Tile right"
            case "top": layout = .tile(.top, app: cleanApp("app")); label = "Tile top"
            case "bottom": layout = .tile(.bottom, app: cleanApp("app")); label = "Tile bottom"
            case "maximize": layout = .tile(.maximize, app: cleanApp("app")); label = "Maximize"
            case "center": layout = .tile(.center, app: cleanApp("app")); label = "Center window"
            case "minimize": layout = .minimize(app: cleanApp("app")); label = "Minimize"
            default: return nil
            }
            return ParsedScreenMapStep(
                action: .native(.windowLayout(layout), label: label),
                done: done)
        case "read_page":
            return ParsedScreenMapStep(action: .readPage, done: false)
        case "answer_user":
            guard let ans = (obj["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !ans.isEmpty
            else { return nil }
            return ParsedScreenMapStep(action: .answer(ans), done: true)
        case "click_element":
            guard let id = (obj["id"] as? NSNumber)?.intValue,
                let el = elements.first(where: { $0.id == id })
            else { return nil }
            let count = ((obj["count"] as? NSNumber)?.intValue == 2) ? 2 : 1
            let sp = CGPoint(x: el.rect.midX, y: el.rect.midY)
            let px = frame.mapping.toImage(screenX: sp.x, screenY: sp.y)
            return ParsedScreenMapStep(
                action: .physical(
                    ParsedCall(
                        action: .click(
                            x: floor(px.x), y: floor(px.y), button: (obj["button"] as? String) == "right" ? .right : .left,
                            count: count),
                        modelSaysRisky: risky,
                        intent: intent.isEmpty ? "Click \(el.label)" : intent),
                    label: el.label, screenPoint: sp),
                done: done)
        case "point_at_element":
            guard let id = (obj["id"] as? NSNumber)?.intValue,
                let el = elements.first(where: { $0.id == id })
            else { return nil }
            let label = (obj["label"] as? String) ?? el.label
            let sp = CGPoint(x: el.rect.midX, y: el.rect.midY)
            let px = frame.mapping.toImage(screenX: sp.x, screenY: sp.y)
            return ParsedScreenMapStep(
                action: .physical(
                    ParsedCall(
                        action: .pointAt(x: floor(px.x), y: floor(px.y), label: label),
                        modelSaysRisky: false,
                        intent: label),
                    label: label, screenPoint: sp),
                done: true)
        case "scroll":
            guard let dy = (obj["dy"] as? NSNumber)?.intValue, dy != 0 else { return nil }
            let clamped = max(-20, min(20, dy))
            return ParsedScreenMapStep(
                action: .physical(
                    ParsedCall(
                        action: .scroll(
                            x: Double(frame.mapping.imageWidth / 2),
                            y: Double(frame.mapping.imageHeight / 2),
                            dx: 0, dy: clamped),
                        modelSaysRisky: false,
                        intent: clamped > 0 ? "Scroll down" : "Scroll up"),
                    label: clamped > 0 ? "Scroll down" : "Scroll up", screenPoint: nil),
                done: done)
        case "type_text", "press_keys":
            guard let parsed = try? Tools.parse(name: name, argumentsJSON: args, mapping: frame.mapping) else {
                return nil
            }
            return ParsedScreenMapStep(
                action: .physical(parsed, label: parsed.action.summary, screenPoint: nil),
                done: done)
        default:
            return nil
        }
    }

    private static func isLikelySingleClickCommand(_ text: String) -> Bool {
        let lower = text.lowercased()
        let multiHints = [
            " and ", " then ", " type ", " write ", " enter ", " search ", " inside ", " into ",
            " send ", " reply ", " fill ", " paste ", " message ",
        ]
        if multiHints.contains(where: { lower.contains($0) }) { return false }
        let singlePrefixes = [
            "open ", "click ", "tap ", "press ", "go to ", "go back to ", "back to ", "show ", "select ", "switch to ",
        ]
        return singlePrefixes.contains(where: { lower.hasPrefix($0) })
    }

    private static func looksLikeQuestion(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.hasSuffix("?") { return true }
        let prefixes = [
            "how many", "how much", "how long", "how ", "what ", "what's ", "who ", "who's ",
            "when ", "where ", "why ", "tell me", "summarize", "explain", "read ",
            "сколько", "что ", "кто ", "когда ", "где ", "почему ", "скажи", "расскажи", "прочитай",
        ]
        return prefixes.contains(where: { lower.hasPrefix($0) }) || lower.contains(" tell me ") || lower.contains(" how many ")
    }

    /// Visual coaching mode ("Guide"): highlights relevant elements on screen and explains steps — never clicks or types.
    private func runGuideMode(_ question: String, focus: Focus?, token: UInt64) async throws -> String {
        recorder.recordRoute("guide", detail: SessionRedactor.sanitize(question))
        var candidates: [ScreenElement] = []
        if permissions.screen {
            if let snap = try? await currentScreenSnapshot(focus: focus, axSeed: [], token: token) {
                let bounds = shouldIncludeWholeDisplay(for: question, focus: focus) ? focus?.displayBounds : focus?.bounds
                candidates = ScreenMap.shortlist(snap.elements, command: question, bounds: bounds, focusBounds: focus?.bounds)
            }
        } else if let focus, permissions.control, let idx = try? await windowIndex.read(focus) {
            candidates = ScreenMap.build(ax: idx.items, ocr: [])
        }
        // Local zero-cost Guide highlight if no AI provider is configured.
        guard let cfg = activeRouterConfig() else {
            if let hit = ScreenMap.matchLocal(command: question, in: candidates) {
                overlay.guideAnnotate(rect: hit.rect, style: .circle, label: hit.label)
                lastTurnWasAnswer = true
                return "Highlighted **\(hit.label)** on screen. (Guide mode never clicks or types.)"
            }
            lastTurnWasAnswer = true
            return "Guide mode is active (read-only). Configure an AI provider in Settings for step-by-step visual coaching, or name a visible button to highlight it locally."
        }
        phase = .thinking
        let reply = try await timed("Plan guidance", token) {
            try await Router.guide(
                config: cfg, command: question, appBundle: focus?.bundle, elements: candidates,
                recentTurns: recentConversationLines(cfg, focus), appNotes: activeAppNotesPrompt(for: focus))
        }
        try check(token)
        times.mark(.reply)
        bill(reply.dollars)
        var answer = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var highlighted = 0
        for call in reply.calls {
            guard let name = call["name"] as? String, let args = call["arguments"] as? String else { continue }
            if name == "guide_highlight_element", let callout = GuideCallout.parse(argumentsJSON: args),
                let el = candidates.first(where: { $0.id == callout.elementID })
            {
                overlay.guideAnnotate(rect: el.rect, style: callout.style, label: callout.label)
                highlighted += 1
            } else if name == "answer_user",
                let data = args.data(using: .utf8),
                let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let text = obj["answer"] as? String, !text.isEmpty
            {
                answer = text
            }
        }
        lastTurnWasAnswer = true
        completed += 1
        times.mark(.verified)
        if !answer.isEmpty { return answer }
        return highlighted > 0
            ? "Highlighted \(highlighted) spot\(highlighted == 1 ? "" : "s") on screen. (Guide mode never clicks.)"
            : "I couldn't spot that control on screen yet."
    }

    /// Text-only screen-map loop (~250–500 ms per round, up to 3 batched steps per round, up to 8 rounds for multi-step research).
    /// Returns nil ONLY if the model asks for a screenshot (`NEED_SCREENSHOT`) so the caller falls back seamlessly to `visual(...)`.
    func screenMapLoop(
        _ config: RouterConfig, _ text: String, _ initial: ScreenSnapshot, _ initialFocus: Focus?, _ token: UInt64
    ) async throws -> String? {
        var snap = initial
        var focus = initialFocus
        var history: [String] = []
        var clickedPoints: [CGPoint] = []
        var pageText: String? = (Self.looksLikeQuestion(text) && permissions.control)
            ? focus.map { AX.visiblePageText(pid: $0.pid) }
            : nil
        let singleClickGoal = Self.isLikelySingleClickCommand(text)
        var lastMessage = "Done."
        var triedAnotherWay = false
        for _ in 0..<8 {
            try check(token)
            phase = .thinking
            log("ScreenMap · \(config.provider.shortName) (\(config.effectiveModel))")
            let searchBounds = shouldIncludeWholeDisplay(for: text, focus: focus) ? focus?.displayBounds : focus?.bounds
            let candidates = ScreenMap.shortlist(
                snap.elements, command: text, bounds: searchBounds, focusBounds: focus?.bounds)
            let openApps = runningAppNames()
            guard !candidates.isEmpty || !openApps.isEmpty else {
                return history.isEmpty ? nil : "No visible controls. Check the result."
            }
            recorder.recordRoute("screenmap_\(config.provider.rawValue)", detail: "\(candidates.count) items")
            let result = try await timed("Plan actions", token) {
                try await Router.screenMap(
                    config, command: text, appBundle: focus?.bundle, openApps: openApps,
                    recentTurns: recentConversationLines(config, focus), pageText: pageText, appNotes: activeAppNotesPrompt(for: focus),
                    elements: candidates, history: history, batch: true, fullAccess: fullAccessMode)
            }
            try check(token)
            times.mark(.reply)
            bill(result.dollars)
            let replyTrimmed = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if result.calls.isEmpty {
                if replyTrimmed.contains("NEED_SCREENSHOT") {
                    log("ScreenMap requested screenshot fallback")
                    return nil
                }
                if !replyTrimmed.isEmpty && replyTrimmed != "Done." {
                    lastTurnWasAnswer = true
                }
                return replyTrimmed.isEmpty ? "Done." : replyTrimmed
            }
            let calls = Array(result.calls.prefix(6))
            var shouldObserve = false
            var markedDone = false
            var clickedSingle = false
            var ranNative = false
            var ranPhysical = false
            var readFreshPage = false
            var batch = ModelTools.Batch()
            calls: for (idx, tool) in calls.enumerated() {
                try check(token)
                // The rest needs the new screen, so look at it first.
                if let next = tool["name"] as? String, !batch.allows(next) { break calls }
                guard let name = tool["name"] as? String, let args = tool["arguments"] as? String,
                    let step = parseScreenMapCall(name: name, args: args, elements: candidates, frame: snap.frame)
                else {
                    // Tell the model once, then let the screenshot path take over with the steps done so far.
                    guard !triedAnotherWay else { return nil }
                    triedAnotherWay = true
                    history.append("A tool call was not usable. Pick an ID from the current list or another tool")
                    shouldObserve = true
                    break calls
                }
                switch step.action {
                case .answer(let answerText):
                    recorder.recordRoute("action", detail: "Answer · \(SessionRedactor.sanitize(String(answerText.prefix(80))))")
                    lastTurnWasAnswer = true
                    completed += 1
                    times.mark(.verified)
                    return answerText
                case .readPage:
                    recorder.recordRoute("action", detail: "Read visible page text")
                    focus = Focus() ?? focus
                    pageText = focus.map { AX.visiblePageText(pid: $0.pid, maxChars: 3000) } ?? ""
                    history.append("Read page text (\(pageText?.count ?? 0) chars)")
                    shouldObserve = true
                    readFreshPage = true
                case .native(let nativeIntent, let label):
                    // Guard against the model calling open_app for the app that is ALREADY frontmost
                    // when the user didn't even mention switching to that app (e.g. "open the third video" -> "Open Safari").
                    if case .openApp(let appName, _) = nativeIntent,
                        let curPID = focus?.pid,
                        let curApp = NSRunningApplication(processIdentifier: curPID),
                        let curName = curApp.localizedName,
                        curName.caseInsensitiveCompare(appName) == .orderedSame,
                        !text.lowercased().contains(appName.lowercased())
                    {
                        if idx < calls.count - 1 { continue }
                        log("Ignored redundant open_app(\(appName)); escalating to screenshot")
                        return nil
                    }
                    recorder.recordRoute("action", detail: "Native · \(label)")
                    if executionMode == .dryRun { return "Dry run: would \(label.lowercased())." }
                    let msg = try await attempt(nativeIntent, focus, token) ?? "\(label) needs the screen"
                    lastMessage = msg
                    ranNative = true
                    let entry = "\(label) (\(msg))"
                    history.append(entry)
                    currentCommandSteps.append(entry)
                    if step.done { markedDone = true }
                    shouldObserve = true
                    batch.finished(nativeIntent)
                    if !step.done {
                        try await settle(after: nativeIntent, token)
                        try check(token)
                        focus = Focus()
                    }
                case .physical(let call, let label, let screenPoint):
                    // Re-observe before using any step that depended on a suppressed click.
                    if let sp = screenPoint,
                        clickedPoints.contains(where: { hypot($0.x - sp.x, $0.y - sp.y) < 28 })
                    {
                        guard !triedAnotherWay else { return "Clicking “\(label)” again had no effect, so I stopped." }
                        triedAnotherWay = true
                        history.append("Clicking '\(label)' had no visible effect. Try another way")
                        shouldObserve = true
                        break calls
                    }
                    recorder.recordRoute("action", detail: "\(call.action.summary) · \(call.intent)")
                    let isIntermediate = idx < calls.count - 1
                    let effect = try await physical(
                        call, snap.frame, focus, fullScreen: true, batchedStep: isIntermediate, token)
                    ranPhysical = true
                    lastMessage = effect.observe ? Self.describe(call.action, label: label) : effect.message
                    if let sp = screenPoint {
                        clickedPoints.append(sp)
                        let entry = "Clicked '\(label)' @\(Int(sp.x)),\(Int(sp.y))"
                        history.append(entry)
                        currentCommandSteps.append(entry)
                        if calls.count == 1 { clickedSingle = true }
                    } else {
                        history.append(call.action.summary)
                        currentCommandSteps.append(call.action.summary)
                    }
                    if step.done { markedDone = true }
                    shouldObserve = effect.observe
                    if !effect.observe { return lastMessage }
                }
            }
            // Stop immediately with ZERO extra thinking rounds once done or a single-click navigation goal succeeded.
            if markedDone || (singleClickGoal && clickedSingle) {
                return lastMessage
            }
            if readFreshPage && !ranNative && !ranPhysical {
                continue
            }
            guard shouldObserve else { return lastMessage }
            // Refresh live screen map for the next round.
            screenSnapshot = nil
            focus = Focus()
            snap = try await currentScreenSnapshot(focus: focus, axSeed: [], token: token)
            if snap.elements.isEmpty && openApps.isEmpty { return "Stopped after the screen changed. Check the result." }
        }
        return "Stopped after 8 rounds. Last step: \(lastMessage)"
    }

    /// What was done, in words worth reading. "Done." tells the person nothing.
    private static func describe(_ action: AgentAction, label: String) -> String {
        switch action {
        case .click(_, _, let button, let count):
            return "\(button == .right ? "Right-clicked" : count == 2 ? "Double-clicked" : "Clicked") \(label)."
        case .typeText(let text): return "Typed “\(text.prefix(60))\(text.count > 60 ? "…" : "")”."
        case .pressKeys: return "\(action.summary.prefix(1).uppercased())\(action.summary.dropFirst())."
        case .scroll(_, _, _, let dy): return dy > 0 ? "Scrolled down." : "Scrolled up."
        default: return "Done."
        }
    }

    private func matchRunningApp(for text: String) -> NSRunningApplication? {
        let lower = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        if lower.contains(" and ") || lower.contains(" then ") { return nil }
        let prefixes = ["switch back to ", "switch to ", "go back to ", "open "]
        guard let prefix = prefixes.first(where: { lower.hasPrefix($0) }) else { return nil }
        var target = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        if target.hasPrefix("the ") { target = String(target.dropFirst(4)) }
        if target.hasSuffix(" app") { target = String(target.dropLast(4)).trimmingCharacters(in: .whitespaces) }
        guard target.count >= 2 else { return nil }
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        guard let idx = DirectIntent.exact(target, in: apps.map { $0.localizedName ?? "" }) else { return nil }
        return apps[idx]
    }

    private func shouldUseFullScreen(for text: String, focus: Focus?) -> Bool {
        guard let focus, let bounds = focus.bounds else { return true }
        let lower = text.lowercased()
        let crossAppHints = [
            "open ", "switch ", "launch ", "go to ", "dock", "menu bar", "desktop", "spotlight",
            "finder", "chrome", "safari", "slack", "mail", "notes", "messages", "terminal",
            "settings", " and ", " then ",
        ]
        if crossAppHints.contains(where: { lower.contains($0) }) { return true }
        let displayArea = max(1, focus.displayBounds.width * focus.displayBounds.height)
        let windowArea = bounds.width * bounds.height
        return (windowArea / displayArea) >= 0.45
    }

    func native(_ control: Control, _ req: Request, _ focus: Focus, _ token: UInt64, suggested: Bool)
        async throws -> String
    {
        try await timed(control.item.role == .toggle ? "Set switch" : "Use control", token, verify: true) {
            try await performNative(control, req, focus, token, suggested: suggested)
        }
    }

    private func performNative(_ control: Control, _ req: Request, _ focus: Focus, _ token: UInt64, suggested: Bool)
        async throws -> String
    {
        try check(token)
        let c = control.item
        if req.verb == .point {
            guard control.valid(in: focus) else { throw CancellationError() }
            times.mark(.dispatch)
            overlay.pointAt(c.center, label: c.label)
            return "Found \(c.label)."
        }
        if executionMode == .dryRun {
            times.mark(.dispatch)
            overlay.previewAction(at: c.center, label: c.label)
            return "Dry run: would act on \(c.label)."
        }
        if executionMode == .guide {
            times.mark(.dispatch)
            overlay.guideAnnotate(rect: c.rect, style: .circle, label: c.label)
            return "Highlighted \(c.label) on screen."
        }
        guard control.valid(in: focus) else { return "Control moved or is covered. Try again." }
        let op = control.operation(req.verb)
        if op == .already {
            if suggested { return "Suggested control \(c.label) already has that value. Check the match." }
            completed += 1
            times.mark(.verified)
            return "\(c.label) already has the requested value."
        }
        if case .toggle = req.verb, c.state == nil { return "Can't read the current switch state." }
        let click = AgentAction.click(
            x: 0, y: 0, button: .left, count: op == .physical && c.role == .row && req.verb == .open ? 2 : 1)
        let review =
            strictConfirmations
            ? (suggested || c.role == .button || c.role == .link || op == .physical
                || (c.role == .toggle && c.state == nil))
            : (suggested || (c.role == .toggle && c.state == nil))
        let intent = suggested ? "Requested “\(req.query)” → \(c.label)" : c.label
        let call = ParsedCall(action: click, modelSaysRisky: review, intent: intent)
        try await approve(call, c.label, focus.bundle, focus, token)
        try check(token)
        guard control.valid(in: focus) else { throw CancellationError() }
        phase = .acting
        times.mark(.dispatch)
        recorder.recordRoute("action", detail: "native \(op) · \(c.label)")
        overlay.feedback(c.center, duration: actionSpeed.pointerDuration)
        if op == .physical {
            try await hands.click(
                at: c.center, button: .left, count: c.role == .row && req.verb == .open ? 2 : 1
            ) {
                self.turn.accepts(token) && control.valid(in: focus)
            }
        } else {
            var result = control.perform(op)
            if result == .actionUnsupported, op == .press, c.role == .toggle,
               case .toggle(let desired?) = req.verb, c.state == !desired {
                result = try await recoveredSwitch(control, desired: desired, focus: focus, token: token)
            }
            // A timed-out AX call may already have committed in the other process.
            // Recover by checking the original node, never by toggling it again.
            if result == .cannotComplete {
                recorder.recordRoute("recovery", detail: "Check state after an Accessibility timeout")
            } else if result != .success {
                throw CaptureError.failed("Accessibility could not confirm the action (\(result.rawValue)). No retry.")
            }
        }
        let confirmed = try await verify(token, within: 1.5) {
            if c.role != .row && !focus.valid() { throw CancellationError() }
            if c.role == .button || c.role == .link, AX.title(control.node) != c.label {
                throw CaptureError.failed("The control changed. I couldn’t verify the result.")
            }
            return control.verified(op, in: focus)
        }
        guard confirmed else {
            throw CaptureError.failed("I couldn’t verify “\(c.label)”. Stopped without repeating the action.")
        }
        completed += 1
        windowIndex.update(control)
        times.mark(.verified)
        return "Verified \(c.label)."
    }

    private static func isSafeNavigationKey(_ combo: KeyCombo, inSendingApp: Bool) -> Bool {
        if combo.isDelete && combo.command { return false }
        if combo.isReturn && inSendingApp { return false }
        let noMods = !combo.command && !combo.shift && !combo.option && !combo.control
        if noMods {
            return [36, 48, 49, 51, 53, 115, 116, 119, 121, 123, 124, 125, 126].contains(combo.keyCode)
        }
        if combo.command && !combo.shift && !combo.option && !combo.control {
            return [49, 37, 17, 3, 15, 8, 0, 6, 33, 30].contains(combo.keyCode)
        }
        if combo.control && !combo.command && !combo.option {
            return combo.keyCode == 48
        }
        return false
    }

    private static func destructiveReason(for call: ParsedCall, target: String?) -> String? {
        if case .pressKeys(let combo, _) = call.action, combo.isDelete && combo.command {
            return "Delete with Command"
        }
        let combined = Request.normalize((target ?? "") + " " + call.intent)
        let terms = Set(combined.split(separator: " ").map(String.init))
        let destructive: Set<String> = [
            "delete", "remove", "trash", "discard", "erase", "reset", "uninstall",
            "buy", "purchase", "pay", "checkout", "transfer", "order", "subscribe", "password",
        ]
        if !terms.isDisjoint(with: destructive) || combined.contains("sign out") || combined.contains("log out") {
            return (target?.isEmpty == false ? target! : call.intent)
        }
        return nil
    }

    @discardableResult
    private func approve(
        _ call: ParsedCall, _ target: String?, _ bundle: String?, _ focus: Focus?, _ token: UInt64
    ) async throws -> Bool {
        try check(token)
        if strictConfirmations, let focus {
            guard focus.valid() else { throw CancellationError() }
        }
        if fullAccessMode {
            // Fast / Full-Access mode: hands-free for everything you ask; only confirm destructive/financial/account actions.
            if let reason = Self.destructiveReason(for: call, target: target) {
                let action = call.action.point == nil ? call.action.summary : "Click"
                let appName = bundle?.split(separator: ".").last.map(String.init) ?? "Mac"
                try await review("\(appName) · \(action) · \(reason)", token)
                return true
            }
            return false
        }
        let policy = SafetyPolicy()
        let inSendingApp = bundle.map(policy.sendingApps.contains) ?? false
        let verdict: SafetyPolicy.Verdict
        if !strictConfirmations, !call.modelSaysRisky,
            case .pressKeys(let combo, _) = call.action,
            Self.isSafeNavigationKey(combo, inSendingApp: inSendingApp)
        {
            verdict = policy.check(
                ParsedCall(action: .move(x: 0, y: 0), modelSaysRisky: false, intent: call.intent),
                frontmostBundleID: bundle, target: target)
        } else if !strictConfirmations, !call.modelSaysRisky, inSendingApp, case .click = call.action {
            // In Balanced mode, allow non-sending navigation/draft clicks inside messaging apps; only ask on Send/risky words.
            verdict = policy.check(
                ParsedCall(action: .move(x: 0, y: 0), modelSaysRisky: false, intent: call.intent),
                frontmostBundleID: bundle, target: target)
        } else {
            let effectiveTarget: String?
            if !strictConfirmations, target?.isEmpty != false {
                effectiveTarget = call.intent.isEmpty ? "UI element" : call.intent
            } else {
                effectiveTarget = target
            }
            verdict = policy.check(call, frontmostBundleID: bundle, target: effectiveTarget)
        }
        if case .ask(let reason) = verdict {
            let name = (target?.isEmpty == false ? target! : reason)
            let action = call.action.point == nil ? call.action.summary : "Click"
            let appName = bundle?.split(separator: ".").last.map(String.init) ?? "Mac"
            let prefix = strictConfirmations ? (bundle ?? "app") : appName
            let detail =
                "\(prefix) · \(action) · \(name)"
                + (call.intent.isEmpty || call.intent == name ? "" : " · " + String(call.intent.prefix(80)))
            try await review(detail, token)
            return true
        }
        return false
    }
    func review(_ detail: String, _ token: UInt64) async throws {
        try await timed("Await approval", token) {
            try await performReview(detail, token)
        }
    }

    private func performReview(_ detail: String, _ token: UInt64) async throws {
        try check(token)
        phase = .needsYou
        let reviewStart = ProcessInfo.processInfo.systemUptime
        recorder.recordApprovalRequested(detail)
        let ok = await withCheckedContinuation { continuation in
            let p = Pending(reason: detail) { continuation.resume(returning: $0) }
            pending = p
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                if self?.pending?.id == p.id { self?.answer(false) }
            }
        }
        try check(token)
        let waitMs = max(0, ProcessInfo.processInfo.systemUptime - reviewStart) * 1000
        recorder.recordApprovalResolved(allowed: ok, waitMs: waitMs)
        times.reviewed(since: reviewStart)
        guard ok else { throw CaptureError.failed("Declined. No action taken.") }
    }
    func answer(_ ok: Bool) {
        if ok {
            // Brief grace period so moving the mouse off the Allow button never cancels the action you just approved.
            ignoreTakeoverUntil = ProcessInfo.processInfo.systemUptime + 1.4
        }
        let current = pending
        pending = nil
        current?.resolve(ok)
    }

    private struct Effect {
        let message: String
        let observe: Bool
    }
    private func physical(
        _ call: ParsedCall, _ frame: Frame, _ focus: Focus?, fullScreen: Bool = false, batchedStep: Bool = false,
        _ token: UInt64
    ) async throws -> Effect {
        try await timed(call.action.timingLabel, token, verify: true) {
            try await performPhysical(call, frame, focus, fullScreen: fullScreen, batchedStep: batchedStep, token)
        }
    }

    private func performPhysical(
        _ call: ParsedCall, _ frame: Frame, _ focus: Focus?, fullScreen: Bool = false, batchedStep: Bool = false,
        _ token: UInt64
    ) async throws -> Effect {
        try check(token)
        if strictConfirmations {
            guard let pinned = focus, pinned.valid(), frame.display == pinned.display else { throw CancellationError() }
        }
        let targetPID = focus?.pid
        let point: CGPoint? = call.action.point.map { x, y in
            let a = frame.mapping.toScreen(imageX: floor(x), imageY: floor(y))
            return CGPoint(x: a.x, y: a.y)
        }
        if executionMode == .dryRun {
            times.mark(.dispatch)
            if let point {
                overlay.previewAction(at: point, label: call.intent.isEmpty ? call.action.summary : call.intent)
            }
            return Effect(message: "Dry run: would \(call.action.summary).", observe: false)
        }
        if executionMode == .guide {
            times.mark(.dispatch)
            if let point {
                overlay.pointAt(point, label: call.intent.isEmpty ? "Look here" : call.intent)
            }
            return Effect(message: "Guide mode: pointed without clicking.", observe: false)
        }
        if case .pointAt(_, _, let label) = call.action, let point {
            times.mark(.dispatch)
            overlay.pointAt(point, label: label)
            return Effect(message: "Pointed to \(label).", observe: false)
        }
        if case .wait(let seconds) = call.action {
            try await Task.sleep(for: .seconds(seconds))
            return Effect(message: "Waited.", observe: true)
        }
        guard permissions.control else { throw CaptureError.failed("Enable Accessibility to use controls.") }
        let before = strictConfirmations
            ? focus.flatMap { f in point.map { f.hit($0) } ?? AX.element(f.app, "AXFocusedUIElement") }
            : (point.map { AX.hit($0) } ?? focus.flatMap { AX.element($0.app, "AXFocusedUIElement") } ?? AX.focusedElement())
        if strictConfirmations && before == nil {
            throw CaptureError.failed("Target unavailable or protected.")
        }
        if let before,
            AX.text(before, "AXSubrole") == "AXSecureTextField"
                || AX.text(before, "AXRole") == "AXSecureTextField"
        {
            throw CaptureError.failed("Stopped — won’t interact with a password field.")
        }
        let label = before.map(AX.title) ?? ""
        let targetBundle = before.flatMap(AX.ownerBundle) ?? focus?.bundle
        var baselineFrame = frame
        let original = frame.fingerprint(around: point)
        let keyboard = point == nil
        let click: Bool = {
            if case .click = call.action { return true }
            return false
        }()
        // In Careful/strict mode, every click/key requires review; in Skydive Smart mode, only risky/messaging actions ask.
        let reviewed = ParsedCall(
            action: call.action,
            modelSaysRisky: strictConfirmations ? (call.modelSaysRisky || click || keyboard) : call.modelSaysRisky,
            intent: call.intent)
        if strictConfirmations, click, let point {
            overlay.pointAt(point, label: label.isEmpty ? "Review click" : String(label.prefix(40)))
        }
        _ = try await approve(reviewed, label, targetBundle, focus, token)
        try check(token)
        func valid() -> Bool {
            guard turn.accepts(token), !Task.isCancelled else { return false }
            if strictConfirmations {
                guard let focus, focus.valid(), let before else { return false }
                let hit = point.map { focus.hit($0) } ?? AX.element(focus.app, "AXFocusedUIElement")
                guard let hit, CFEqual(hit, before), AX.title(hit) == label else { return false }
                return true
            }
            // In live non-strict mode, never abort mid-word just because an autocomplete popup or DOM re-render
            // swapped AX node wrappers, or because the mouse is on a second monitor. Only stop if the user
            // switched apps away during typing or focus entered a password field.
            if keyboard, let targetPID,
                let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                frontPID != targetPID
            {
                return false
            }
            if let cur = point.map({ AX.hit($0) }) ?? AX.focusedElement(),
                AX.text(cur, "AXSubrole") == "AXSecureTextField" || AX.text(cur, "AXRole") == "AXSecureTextField"
            {
                return false
            }
            return true
        }
        guard valid() else { throw CancellationError() }
        if strictConfirmations && (click || keyboard || call.modelSaysRisky) {
            let now = try await capturer.capture(fresh: true).crop(fullScreen ? nil : focus?.bounds)
            try check(token)
            guard valid(), frame.mapping == now.mapping,
                !FrameGate.differs(original, now.fingerprint(around: point), pixelThreshold: 18, fraction: 0.04)
            else {
                throw CaptureError.failed("Target changed. Ask again.")
            }
        }
        // Earlier calls in a batch may have changed the screen since the model saw it.
        // For keys, compare against the field immediately before input, not the pre-click frame.
        if keyboard && !strictConfirmations {
            let fresh = try await capturer.capture(fresh: true)
            let baseline = fullScreen ? fresh : try fresh.crop(focus?.bounds)
            try check(token)
            guard valid(), baseline.mapping == frame.mapping else { throw CancellationError() }
            baselineFrame = baseline
        }
        phase = .acting
        times.mark(.dispatch)
        let actionDetail: String = {
            switch call.action {
            case .typeText(let text): return "Type “\(SessionRedactor.sanitize(text))”"
            default: return call.action.summary
            }
        }()
        recorder.recordRoute("exec", detail: "\(actionDetail) · \(SessionRedactor.sanitize(call.intent))")
        if pending == nil, let panel = NSApp.windows.first(where: { $0 is GliderPanel }) as? GliderPanel, panel.isKeyWindow {
            panel.allowKey = false
            panel.resignKey()
        }
        if let point { overlay.feedback(point, duration: actionSpeed.pointerDuration) }
        let originalToggle = before.flatMap { AX.role($0) == .toggle ? AX.state($0) : nil }
        switch call.action {
        case .click(_, _, let button, let count):
            if executionMode == .background, button == .left, count == 1, let before,
                AX.actions(before).contains(kAXPressAction as String)
            {
                let result = AXUIElementPerformAction(before, kAXPressAction as CFString)
                guard result == .success || result == .cannotComplete else {
                    throw CaptureError.failed("Background press failed. Stopped without clicking again.")
                }
                recorder.recordRoute("bg_ax_press", detail: label)
            } else {
                try await hands.click(at: point!, button: button, count: count, valid: valid)
            }
        case .move:
            if executionMode != .background { hands.move(to: point!) }
        case .scroll(_, _, let dx, let dy): hands.scroll(at: point!, dx: dx, dy: dy)
        case .typeText(let text):
            excludeFromSession = true
            let isChat = DictationComposer.isChatApp(bundleID: focus?.bundle)
            if executionMode == .background, let before,
                ["AXTextField", "AXTextArea", "AXComboBox"].contains(AX.text(before, "AXRole") ?? ""),
                let existing = AX.text(before, "AXValue")
            {
                let nextVal = existing + text
                let result = AXUIElementSetAttributeValue(before, kAXValueAttribute as CFString, nextVal as CFTypeRef)
                guard result == .success || result == .cannotComplete else {
                    throw CaptureError.failed("Background insert failed. Stopped without typing again.")
                }
                recorder.recordRoute("bg_ax_type", detail: "Background AX insert")
            } else {
                try await hands.type(text, shiftReturnForNewline: isChat, valid: valid)
            }
            if let pid = focus?.pid {
                dictationTargetPID = pid
                dictationUpdatedAt = ProcessInfo.processInfo.systemUptime
                dictationLastTyped = String((dictationLastTyped + text).suffix(600))
            }
        case .pressKeys(let combo, _):
            hands.press(combo)
            if combo.keyCode == 36 && !combo.shift {
                dictationTargetLanguage = nil
                dictationLastTyped = ""
            }
        default: break
        }
        try check(token)
        if case .move = call.action { return Effect(message: "Pointer moved.", observe: true) }
        screenSnapshot = nil
        // Prefer the target's state over screen motion. A blinking caret elsewhere
        // cannot prove that a checkbox changed or that the requested field has focus.
        if case .click(_, _, .left, 1) = call.action, let before,
            originalToggle != nil || AX.role(before) == .field
        {
            let matched = try await verify(token, within: 1.2) {
                guard focus?.valid() != false else { throw CancellationError() }
                if let old = originalToggle { return AX.state(before) == !old }
                return AX.bool(before, "AXFocused") == true
            }
            guard matched else { throw CaptureError.failed("Couldn’t confirm the control changed. Stopped without retrying.") }
            times.mark(.verified)
            completed += 1
            return Effect(message: "Verified the control state.", observe: true)
        }
        let message = try await observeTransition(from: baselineFrame, at: point, focus: focus,
                                                  fullScreen: fullScreen, batchedStep: batchedStep, token: token)
        return Effect(message: message, observe: true)
    }

    private func visual(
        _ config: RouterConfig, _ text: String, _ initial: Frame, _ initialFocus: Focus?, fullScreen: Bool,
        done: [String] = [], _ token: UInt64
    ) async throws -> String {
        var current = initial
        var focus = initialFocus
        // Marked, so doing the same thing once more is not taken for a repeat.
        var history = done.map { "Already done: \($0)" }
        var triedAnotherWay = false
        var tier: VisionTier = preferDetail ? .detail : .budget
        let maxSteps = strictConfirmations ? 5 : 10
        let allowBatch = !strictConfirmations
        for _ in 0..<maxSteps {
            try check(token)
            if strictConfirmations {
                guard focus?.valid() == true else { throw CancellationError() }
            }
            phase = .thinking
            times.mark(.frame)
            let activeModel = tier == .budget ? config.effectiveModel : config.effectiveDetailModel
            log("Vision · \(config.provider.shortName) (\(activeModel))")
            recorder.recordRoute("vision_\(config.provider.rawValue)", detail: activeModel)
            var activeFrame = current
            var result = try await timed("Visual reasoning", token) {
                try await Router.vision(
                    config, command: text, frame: activeFrame, history: history, tier: tier, batch: allowBatch,
                    recentTurns: recentConversationLines(config, focus),
                    appNotes: activeAppNotesPrompt(for: focus))
            }
            try check(token)
            times.mark(.reply)
            bill(result.dollars)
            if tier.needsDetail(reply: result.text, callCount: result.calls.count) {
                if strictConfirmations { guard focus?.valid() == true else { throw CancellationError() } }
                tier = .detail
                log("More visual detail requested · \(config.effectiveDetailModel)")
                recorder.recordRoute("vision_detail_\(config.provider.rawValue)", detail: config.effectiveDetailModel)
                let captured = try await captureForObservation(fresh: true, token: token)
                current = fullScreen ? captured : try captured.crop(focus?.bounds)
                activeFrame = current
                try check(token)
                result = try await timed("Visual reasoning", token) {
                    try await Router.vision(
                        config, command: text, frame: activeFrame, history: history, tier: tier, batch: allowBatch,
                        recentTurns: recentConversationLines(config, focus),
                        appNotes: activeAppNotesPrompt(for: focus))
                }
                try check(token)
                bill(result.dollars)
            }
            if result.calls.isEmpty {
                let answer = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if history.isEmpty && !answer.isEmpty && answer != "Done." { lastTurnWasAnswer = true }
                return answer.isEmpty ? "No further action proposed." : answer
            }
            let calls = allowBatch ? Array(result.calls.prefix(3)) : result.calls
            if !allowBatch && calls.count != 1 { return "Stopped before taking multiple actions." }
            var shouldObserve = false
            var lastMessage = "Done."
            for (idx, tool) in calls.enumerated() {
                try check(token)
                guard let name = tool["name"] as? String, let args = tool["arguments"] as? String else {
                    return "Stopped on invalid action."
                }
                let parsed = try Tools.parse(name: name, argumentsJSON: args, mapping: activeFrame.mapping)
                let isScroll = if case .scroll = parsed.action { true } else { false }
                if history.contains(parsed.action.summary), !isScroll {
                    guard !triedAnotherWay, !strictConfirmations else {
                        return "Repeating “\(parsed.action.summary)” had no effect, so I stopped."
                    }
                    triedAnotherWay = true
                    history.append("That did nothing the first time. Try another way")
                    shouldObserve = true
                    break
                }
                recorder.recordRoute("action", detail: "\(parsed.action.summary) · \(parsed.intent)")
                let isIntermediate = idx < calls.count - 1
                let effect = try await physical(
                    parsed, activeFrame, focus, fullScreen: fullScreen, batchedStep: isIntermediate, token)
                lastMessage = effect.observe ? Self.describe(parsed.action, label: parsed.intent) : effect.message
                history.append(parsed.action.summary)
                shouldObserve = effect.observe
                if !effect.observe { return lastMessage }
            }
            guard shouldObserve else { return lastMessage }
            if !strictConfirmations { focus = Focus() }
            let captured = try await captureForObservation(fresh: true, token: token)
            current = fullScreen ? captured : try captured.crop(focus?.bounds)
        }
        return "Reached the step limit. Check the result."
    }

    // Live voice mode uses a single socket. Actions are accepted only after response.done
    // for the current response and the exact frame that was attached to it.
    private func connect() {
        guard let key = KeyStore.load(), !key.isEmpty, permissions.screen else {
            let hasKey = KeyStore.load()?.isEmpty == false
            recorder.recordDiagnostic("live_blocked", details: ["has_key": hasKey, "perm_screen": permissions.screen])
            stop(reason: hasKey ? "Live voice requires Screen Recording permission." : "Live voice requires an OpenAI API key in Settings.")
            return
        }
        phase = .connecting
        said = "Connecting to Live voice…"
        sessionModel = model
        ready = false
        let token = turn.epoch
        job = Task { [weak self] in
            guard let self else { return }
            if self.micOn && !self.permissions.mic {
                _ = await VoiceIO.requestMic()
                self.refreshPermissions()
                guard self.isOn, self.turn.accepts(token) else { return }
                if !self.permissions.mic {
                    self.recorder.recordDiagnostic("live_mic_denied")
                    self.stop(reason: "Microphone access is off. Allow Glider in System Settings → Privacy & Security → Microphone.")
                    return
                }
            }
            guard self.isOn, self.turn.accepts(token) else { return }
            let socket = RealtimeConnection()
            self.connection = socket
            self.liveMic = self.micOn && self.permissions.mic
            self.recorder.recordDiagnostic(
                "live_connecting", details: ["model": self.sessionModel, "live_mic": self.liveMic])
            socket.onClose = { [weak self, weak socket] reason in
                Task { @MainActor in
                    guard let self, let socket, self.connection === socket else { return }
                    self.recorder.recordDiagnostic("live_closed", details: ["reason": reason ?? "normal"])
                    self.stop(reason: reason ?? "Disconnected.")
                }
            }
            socket.onEvent = { [weak self, weak socket] raw in
                DispatchQueue.main.async {
                    guard let self, let socket, self.connection === socket else { return }
                    self.event(raw, socket)
                }
            }
            socket.connect(apiKey: key, model: self.sessionModel)
        }
    }
    private func liveRequest() {
        guard let socket = connection, ready, !waiting else { return }
        let epoch = turn.epoch
        waiting = true
        phase = .thinking
        job = Task {
            do {
                if let priming {
                    await priming.value
                    try check(epoch)
                    self.priming = nil
                }
                let f = Focus()
                let frame = try await capturer.capture(fresh: liveSteps > 0).crop(f?.bounds)
                try check(epoch)
                guard let jpeg = frame.jpeg else { throw CancellationError() }
                times.mark(.frame)
                liveFrame = frame
                liveFocus = f
                let m = frame.mapping
                socket.send(
                    Realtime.screenImage(
                        jpeg: jpeg,
                        note: "Current screen \(m.imageWidth)x\(m.imageHeight). Use pixels of this image only.")
                )
                if let t = liveTyped {
                    socket.send(Realtime.userText(t))
                    liveTyped = nil
                }
                if spokenTurn {
                    socket.send(Realtime.createResponse)
                } else {
                    socket.send(["type": "response.create", "response": ["output_modalities": ["text"]]])
                }
            } catch {
                if turn.accepts(epoch) { stop(reason: error.localizedDescription) }
            }
        }
    }
    private func event(_ raw: String, _ socket: RealtimeConnection) {
        guard let data = raw.data(using: .utf8),
            let e = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        let response = e["response"] as? [String: Any]
        let rid = (e["response_id"] ?? response?["id"]) as? String
        if e["type"] as? String == "response.created" {
            guard waiting, let rid, turn.bind(rid, to: turn.epoch) else {
                stop(reason: "Unexpected response. Stopped.")
                return
            }
            return
        }
        if let rid, turn.responseID != rid { return }
        switch Realtime.parse(raw) {
        case .created:
            recorder.recordDiagnostic("live_session_created", details: ["live_mic": liveMic])
            socket.send(
                Realtime.sessionUpdate(
                    model: sessionModel, voice: voice, voiceInput: liveMic, imageWidth: 1280, imageHeight: 1280)
            )
        case .sessionReady:
            guard !ready else { return }
            ready = true
            recorder.recordDiagnostic("live_session_ready", details: ["live_mic": liveMic])
            if liveMic {
                let rec = recorder
                voiceIO.onMicLevel = { [weak self] level in
                    Task { @MainActor [weak self] in self?.micLevel = level }
                }
                voiceIO.onMicChunk = { [weak socket, weak rec] chunk in
                    rec?.appendLiveMicChunk(chunk)
                    socket?.send(Realtime.appendAudio(chunk))
                }
                do {
                    try voiceIO.start(listen: true)
                    recorder.recordDiagnostic("live_mic_started")
                } catch {
                    recorder.recordDiagnostic("live_mic_failed", details: ["error": error.localizedDescription])
                    stop(reason: error.localizedDescription)
                    return
                }
            }
            if liveTyped != nil {
                liveRequest()
            } else {
                phase = .listening
                said = "Listening… just speak."
            }
        case .userStartedSpeaking:
            voiceIO.interrupt()
            if waiting || phase == .acting || phase == .needsYou {
                let reconnect = isOn
                stop(reason: "Interrupted.")
                if reconnect { start() }
                return
            }
            cancelWork()
            spokenTurn = true
            begin()
            recorder.beginLiveVoiceTurn(focusBundle: Focus()?.bundle ?? "unknown")
            // Start the local stream during speech. Never upload a provisional frame.
            // Only the current turn may send an image, after the utterance ends.
            priming = Task { [weak self] in
                guard let self, self.permissions.screen, !Task.isCancelled else { return }
                _ = try? await self.capturer.capture()
            }
        case .userStoppedSpeaking:
            if spokenTurn {
                started = ProcessInfo.processInfo.systemUptime
                times = StepTimes(now: started)
                recorder.endLiveVoiceSpeech()
                liveRequest()
            }
        case .audio(let pcm):
            times.mark(.reply)
            if spokenTurn {
                recorder.appendLiveReplyAudio(pcm)
                voiceIO.play(pcm16: pcm)
            }
        case .assistantTextDelta(let s):
            times.mark(.reply)
            said += s
        case .assistantTextDone(let s): if !s.isEmpty { said = s; reply = s }
        case .toolCall(let id, let name, let args):
            guard waiting, rid != nil else { return }
            times.mark(.reply)
            if liveCall != nil { duplicateCall = true }
            liveCall = (id, name, args)
        case .responseDone(let status):
            guard waiting, rid != nil else { return }
            waiting = false
            times.mark(.reply)
            turn.invalidate()
            bill(Pricing.usd(model: sessionModel, usage: response?["usage"] as? [String: Any] ?? [:]))
            guard status == "completed", !duplicateCall else {
                stop(reason: "Incomplete or multiple actions. Stopped.")
                return
            }
            if let output = response?["output"] as? [[String: Any]] {
                let calls = output.filter { $0["type"] as? String == "function_call" }
                guard calls.count <= 1 else {
                    stop(reason: "Multiple actions. Stopped.")
                    return
                }
                if let call = calls.first {
                    guard let id = call["call_id"] as? String, let name = call["name"] as? String,
                        let args = call["arguments"] as? String, call["status"] as? String == "completed"
                    else {
                        stop(reason: "Incomplete tool call.")
                        return
                    }
                    liveCall = (id, name, args)
                } else {
                    liveCall = nil
                }
            }
            guard let (id, name, args) = liveCall, let frame = liveFrame else {
                finish(said)
                liveFrame = nil
                liveFocus = nil
                return
            }
            liveCall = nil
            liveSteps += 1
            recorder.recordRoute("live_tool", detail: name)
            let epoch = turn.epoch
            let f = liveFocus
            job = Task {
                do {
                    let call = try Tools.parse(name: name, argumentsJSON: args, mapping: frame.mapping)
                    let outcome = try await physical(call, frame, f, fullScreen: f?.bounds == nil, epoch)
                    try check(epoch)
                    socket.send(Realtime.toolResult(callID: id, output: outcome.message))
                    if outcome.observe && liveSteps < 5 { liveRequest() } else { finish(outcome.message) }
                } catch {
                    guard turn.accepts(epoch) else { return }
                    socket.send(Realtime.toolResult(callID: id, output: "Stopped. No retry."))
                    finish(error.localizedDescription, error: error.localizedDescription)
                }
            }
        case .error(let s):
            recorder.recordDiagnostic("live_server_error", details: ["error": s])
            stop(reason: s)
        case .other: break
        }
    }

    // MARK: Demo (no key, no network, no clicks)

    func runDemo() {
        guard !isOn, !demoRunning else { return }
        demoRunning = true
        activity = []
        overlay.rebuild()
        overlay.setActive(true)
        Task {
            let screen = NSScreen.screens.first!
            let b = CGDisplayBounds(screen.displayID ?? CGMainDisplayID())
            let steps: [(String, CGPoint, String)] = [
                (
                    "This is how Glider shows you where things are.", CGPoint(x: b.minX + 22, y: b.minY + 12),
                    "Apple menu"
                ),
                (
                    "It flies its own pointer, so you always see what it is about to touch.",
                    CGPoint(x: b.midX, y: b.midY), "Middle of the screen"
                ),
                ("Your menu bar icons live up here.", CGPoint(x: b.maxX - 140, y: b.minY + 12), "Menu bar"),
                (
                    "In a real session it clicks and types here, and asks before sending or deleting.",
                    CGPoint(x: b.midX, y: b.maxY - 40), "Dock"
                ),
            ]
            for (line, point, label) in steps {
                guard demoRunning else { break }
                said = line
                phase = .acting
                await overlay.flyPointer(to: point, duration: 0.45)
                overlay.pointAt(point, label: label)
                log("Point at \(label)")
                try? await Task.sleep(nanoseconds: 1_800_000_000)
            }
            if demoRunning {
                said = "Demo done. Try a local command."
                demoRunning = false
                phase = .idle
                overlay.setActive(false)
            }
        }
    }

    // MARK: Helpers

    func refreshPermissions() {
        permissions = Permissions.current()
        refreshInputMute()
    }

    func refreshInputMute() {
        guard fixturePID == nil else {
            inputMutedDevice = nil
            return
        }
        if let status = VoiceIO.defaultInputStatus(), status.isEffectivelySilent {
            inputMutedDevice = status.name
            recorder.recordDiagnostic(
                "mic_hardware_muted",
                details: ["device": status.name, "muted": status.muted, "volume": status.volume ?? -1])
        } else {
            inputMutedDevice = nil
        }
    }

    func unmuteInput() {
        _ = VoiceIO.unmuteDefaultInput()
        refreshInputMute()
        if inputMutedDevice == nil {
            if isOn && mode != .live && micOn {
                said = "Microphone unmuted — listening…"
                if !dictating { dictate(preserveStatus: true) }
            } else {
                said = "Microphone unmuted."
            }
        }
    }

    private func log(_ line: String) {
        activity.append(line)
        if activity.count > 30 { activity.removeFirst(activity.count - 30) }
    }

    static func quote(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}

extension AgentAction {
    var isPointOnly: Bool {
        switch self {
        case .pointAt, .wait: return true
        default: return false
        }
    }
}

struct Permissions: Equatable {
    var screen: Bool, control: Bool, mic: Bool
    static func current() -> Permissions {
        Permissions(
            screen: ScreenCapturer.hasPermission, control: InputExecutor.hasPermission,
            mic: VoiceIO.micPermission == .authorized)
    }
    var allGood: Bool { screen && control && mic }
}
