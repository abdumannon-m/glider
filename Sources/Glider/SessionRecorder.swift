import AVFoundation
import Foundation
import GliderCore

/// Opt-in local voice and action session recorder for debugging and benchmarking.
/// When enabled, saves per-turn WAV clips and a structured JSON Lines log privately on this Mac.
@MainActor
final class SessionRecorder {
    struct TurnState {
        let id: Int
        let source: String
        let mode: String
        let focusBundle: String
        var command: String
        let startUptime: TimeInterval
        var submitUptime: TimeInterval?
        var speechEndUptime: TimeInterval?
        var speechEndTrigger: String?
        var audioFile: String?
        var audioDurationSec: Double?
        var replyAudioFile: String?
        var replyAudioDurationSec: Double?
        var firstReplyAudioMs: Double?
        var partialCount = 0
        var lastPartial = ""
        var firstQuickIntent: QuickIntent?
        var selfCorrected = false
        var routes: [String] = []
        var usedPreparation = false
        var reusedOCR = false
        var escalatedToTerra = false
        var approvalCount = 0
        var approvalDenied = false
    }

    private final class AudioSink: @unchecked Sendable {
        private let queue = DispatchQueue(label: "glider.trace.audio", qos: .utility)
        private var micWriter: PCM16WavWriter?
        private var replyWriter: PCM16WavWriter?
        private var lastMicDuration = 0.0
        private var lastReplyDuration = 0.0
        private var preRoll = PCMPreRollBuffer(maxBytes: 24_000 * 2)  // ~1.0s at 24kHz mono PCM16
        private var capturingLiveMic = false

        func startMicFile(url: URL, sampleRate: Int, usePreRoll: Bool) {
            queue.async {
                _ = self.micWriter?.finish()
                self.lastMicDuration = 0
                self.micWriter = try? PCM16WavWriter(url: url, sampleRate: sampleRate, channels: 1)
                if usePreRoll {
                    let prefix = self.preRoll.drain()
                    if !prefix.isEmpty { self.micWriter?.append(pcm16: prefix) }
                    self.capturingLiveMic = true
                } else {
                    self.capturingLiveMic = false
                }
            }
        }

        func appendDictationFloats(_ samples: [Float]) {
            queue.async {
                self.micWriter?.append(floats: samples)
            }
        }

        func appendLiveMicChunk(_ pcm16: Data) {
            queue.async {
                if self.capturingLiveMic, let writer = self.micWriter {
                    writer.append(pcm16: pcm16)
                } else {
                    self.preRoll.append(pcm16)
                }
            }
        }

        func finishMicFile(completion: @escaping (Double) -> Void) {
            queue.async {
                self.capturingLiveMic = false
                if let writer = self.micWriter {
                    self.lastMicDuration = writer.finish().durationSec
                    self.micWriter = nil
                }
                let dur = self.lastMicDuration
                DispatchQueue.main.async { completion(dur) }
            }
        }

        func startReplyFile(url: URL, sampleRate: Int = 24_000) {
            queue.async {
                _ = self.replyWriter?.finish()
                self.lastReplyDuration = 0
                self.replyWriter = try? PCM16WavWriter(url: url, sampleRate: sampleRate, channels: 1)
            }
        }

        func appendReplyChunk(_ pcm16: Data) {
            queue.async {
                self.replyWriter?.append(pcm16: pcm16)
            }
        }

        func finishReplyFile(completion: @escaping (Double) -> Void) {
            queue.async {
                if let writer = self.replyWriter {
                    self.lastReplyDuration = writer.finish().durationSec
                    self.replyWriter = nil
                }
                let dur = self.lastReplyDuration
                DispatchQueue.main.async { completion(dur) }
            }
        }

        func resetAll() {
            queue.async {
                self.capturingLiveMic = false
                self.preRoll.clear()
                _ = self.micWriter?.finish()
                self.micWriter = nil
                _ = self.replyWriter?.finish()
                self.replyWriter = nil
            }
        }
    }

    private let ioQueue = DispatchQueue(label: "glider.trace.jsonl", qos: .utility)
    private let audio = AudioSink()
    private let iso = ISO8601DateFormatter()

    private(set) var isRecording = false
    private(set) var sessionURL: URL?
    private var logURL: URL?
    private var sessionStartUptime = 0.0
    private var nextTurnID = 0
    private var completedTurns = 0
    private var totalUsd = 0.0
    private var activeTurn: TurnState?

    init() {
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    static func defaultBaseDirectory() -> URL {
        if let env = ProcessInfo.processInfo.environment["GLIDER_RECORD_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env, isDirectory: true)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/Application Support/Glider/voice-sessions", isDirectory: true)
    }

    @discardableResult
    func startSession(baseDirectory: URL? = nil, settings: [String: Any]) throws -> URL {
        if isRecording { stopSession() }
        let root = baseDirectory ?? Self.defaultBaseDirectory()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folderName = "session-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(6))"
        let dir = root.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let log = dir.appendingPathComponent("session.jsonl")
        FileManager.default.createFile(atPath: log.path, contents: nil)

        sessionURL = dir
        logURL = log
        sessionStartUptime = ProcessInfo.processInfo.systemUptime
        nextTurnID = 0
        completedTurns = 0
        totalUsd = 0
        activeTurn = nil
        isRecording = true

        var payload: [String: Any] = [
            "type": "session_start",
            "session_id": folderName,
            "started_at": iso.string(from: Date()),
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.6.0",
        ]
        for (k, v) in settings { payload[k] = v }
        writeEvent(payload)
        return dir
    }

    func stopSession() {
        guard isRecording else { return }
        if activeTurn != nil {
            finishTurn(
                outcome: "Session recording stopped.",
                completedSteps: 0,
                times: StepTimes(),
                dollars: 0,
                costLabel: "$0 API",
                error: nil,
                cancelled: true)
        }
        audio.resetAll()
        writeEvent([
            "type": "session_end",
            "ended_at": iso.string(from: Date()),
            "duration_s": round3(ProcessInfo.processInfo.systemUptime - sessionStartUptime),
            "turns": completedTurns,
            "total_usd": totalUsd,
        ])
        isRecording = false
    }

    func recordDiagnostic(_ event: String, details: [String: Any] = [:]) {
        guard isRecording else { return }
        var payload: [String: Any] = [
            "type": "diagnostic",
            "event": event,
            "at": iso.string(from: Date()),
            "session_ms": round2(max(0, ProcessInfo.processInfo.systemUptime - sessionStartUptime) * 1000),
        ]
        for (k, v) in details {
            if let s = v as? String {
                payload[k] = SessionRedactor.sanitize(s)
            } else {
                payload[k] = v
            }
        }
        writeEvent(payload)
    }

    // MARK: - Dictation hooks

    func beginDictationTurn(mode: String, autoFinish: Bool, focusBundle: String) {
        guard isRecording else { return }
        let id = allocateTurnID()
        let now = ProcessInfo.processInfo.systemUptime
        activeTurn = TurnState(
            id: id, source: "dictate", mode: mode, focusBundle: focusBundle,
            command: "", startUptime: now)
        writeEvent([
            "type": "dictation_start",
            "turn": id,
            "t_ms": 0,
            "mode": mode,
            "auto_finish": autoFinish,
            "focus_bundle": focusBundle,
        ])
    }

    func attachDictationAudio(sampleRate: Int) {
        guard isRecording, var turn = activeTurn, let dir = sessionURL else { return }
        let filename = String(format: "turn-%03d.wav", turn.id)
        turn.audioFile = filename
        activeTurn = turn
        audio.startMicFile(url: dir.appendingPathComponent(filename), sampleRate: sampleRate, usePreRoll: false)
        writeEvent([
            "type": "audio_start",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.startUptime),
            "file": filename,
            "sample_rate": sampleRate,
        ])
    }

    /// Safe to invoke from the audio engine tap thread.
    nonisolated func appendDictationBuffer(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, let channelData = buffer.floatChannelData else { return }
        let count = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: count)
        if channels == 1 {
            let src = channelData[0]
            for i in 0..<count { mono[i] = src[i] }
        } else {
            let inv = 1.0 / Float(channels)
            for c in 0..<channels {
                let src = channelData[c]
                for i in 0..<count { mono[i] += src[i] * inv }
            }
        }
        audio.appendDictationFloats(mono)
    }

    func recordPartialTranscript(_ text: String) {
        guard isRecording, var turn = activeTurn else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != turn.lastPartial else { return }
        turn.partialCount += 1
        turn.lastPartial = trimmed
        let qi = QuickIntent(trimmed)
        if turn.firstQuickIntent == nil, let qi { turn.firstQuickIntent = qi }
        activeTurn = turn
        writeEvent([
            "type": "partial",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.startUptime),
            "seq": turn.partialCount,
            "text": SessionRedactor.sanitize(trimmed),
            "quick_intent": qi != nil,
            "visual": qi?.visual ?? false,
        ])
    }

    func recordSpeechEnd(trigger: String, endUptime: TimeInterval, voicedSec: Double, quietSec: Double) {
        guard isRecording, var turn = activeTurn else { return }
        turn.speechEndUptime = endUptime
        turn.speechEndTrigger = trigger
        activeTurn = turn
        let turnID = turn.id
        let startUptime = turn.startUptime
        let audioFile = turn.audioFile ?? ""
        audio.finishMicFile { [weak self] dur in
            guard let self else { return }
            if var current = self.activeTurn, current.id == turnID {
                current.audioDurationSec = dur
                self.activeTurn = current
            }
            self.writeEvent([
                "type": "speech_end",
                "turn": turnID,
                "t_ms": self.elapsedMs(since: startUptime),
                "trigger": trigger,
                "voiced_s": self.round3(voicedSec),
                "quiet_s": self.round3(quietSec),
                "audio_file": audioFile,
                "audio_duration_s": self.round3(dur),
            ])
        }
    }

    // MARK: - Live voice hooks

    /// Safe to invoke from the VoiceIO mic callback thread.
    nonisolated func appendLiveMicChunk(_ pcm16: Data) {
        audio.appendLiveMicChunk(pcm16)
    }

    func beginLiveVoiceTurn(focusBundle: String) {
        guard isRecording, let dir = sessionURL else { return }
        let id = allocateTurnID()
        let now = ProcessInfo.processInfo.systemUptime
        let filename = String(format: "turn-%03d.wav", id)
        var turn = TurnState(
            id: id, source: "live_voice", mode: Engine.live.rawValue, focusBundle: focusBundle,
            command: "(live voice)", startUptime: now)
        turn.audioFile = filename
        turn.routes = ["live_voice"]
        activeTurn = turn
        audio.startMicFile(url: dir.appendingPathComponent(filename), sampleRate: 24_000, usePreRoll: true)
        writeEvent([
            "type": "live_speech_start",
            "turn": id,
            "t_ms": 0,
            "focus_bundle": focusBundle,
            "audio_file": filename,
        ])
    }

    func endLiveVoiceSpeech() {
        guard isRecording, var turn = activeTurn, turn.source == "live_voice" else { return }
        let now = ProcessInfo.processInfo.systemUptime
        turn.speechEndUptime = now
        turn.submitUptime = now
        turn.speechEndTrigger = "live_vad"
        activeTurn = turn
        let turnID = turn.id
        let startUptime = turn.startUptime
        let audioFile = turn.audioFile ?? ""
        audio.finishMicFile { [weak self] dur in
            guard let self else { return }
            if var current = self.activeTurn, current.id == turnID {
                current.audioDurationSec = dur
                self.activeTurn = current
            }
            self.writeEvent([
                "type": "speech_end",
                "turn": turnID,
                "t_ms": self.elapsedMs(since: startUptime),
                "trigger": "live_vad",
                "audio_file": audioFile,
                "audio_duration_s": self.round3(dur),
            ])
        }
    }

    func appendLiveReplyAudio(_ pcm16: Data) {
        guard isRecording, var turn = activeTurn, let dir = sessionURL else { return }
        if turn.replyAudioFile == nil {
            let filename = String(format: "turn-%03d-reply.wav", turn.id)
            turn.replyAudioFile = filename
            if let end = turn.speechEndUptime {
                turn.firstReplyAudioMs = max(0, ProcessInfo.processInfo.systemUptime - end) * 1000
            }
            activeTurn = turn
            audio.startReplyFile(url: dir.appendingPathComponent(filename), sampleRate: 24_000)
        }
        audio.appendReplyChunk(pcm16)
    }

    // MARK: - Command & execution hooks

    func recordPrepared(intent: QuickIntent, matches: Int, ranked: Int, ocr: Int?) {
        guard isRecording, let turn = activeTurn else { return }
        writeEvent([
            "type": "prepared",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.startUptime),
            "query": SessionRedactor.sanitize(intent.request.query),
            "visual": intent.visual,
            "matches": matches,
            "ranked": ranked,
            "ocr_items": ocr as Any,
        ])
    }

    func beginSubmission(
        text: String, mode: String, focusBundle: String, spokenAt: TimeInterval?, fromDictation: Bool
    ) {
        guard isRecording else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let safeText = SessionRedactor.sanitize(text)
        let finalIntent = QuickIntent(text)
        var turn: TurnState
        if fromDictation, var existing = activeTurn, existing.source == "dictate", existing.submitUptime == nil {
            existing.command = safeText
            existing.submitUptime = now
            if let spokenAt { existing.speechEndUptime = spokenAt }
            if let first = existing.firstQuickIntent, let finalIntent, first != finalIntent {
                existing.selfCorrected = true
            }
            turn = existing
        } else {
            let id = allocateTurnID()
            turn = TurnState(
                id: id, source: fromDictation ? "dictate" : "typed", mode: mode,
                focusBundle: focusBundle, command: safeText, startUptime: now)
            turn.submitUptime = now
            turn.speechEndUptime = spokenAt
        }
        activeTurn = turn
        var event: [String: Any] = [
            "type": "turn_start",
            "turn": turn.id,
            "source": turn.source,
            "mode": mode,
            "focus_bundle": focusBundle,
            "command": safeText,
            "partial_count": turn.partialCount,
            "self_corrected": turn.selfCorrected,
        ]
        if let end = turn.speechEndUptime {
            event["speech_end_to_submit_ms"] = round2(max(0, now - end) * 1000)
        }
        writeEvent(event)
    }

    func recordRoute(_ route: String, detail: String? = nil) {
        guard isRecording, var turn = activeTurn else { return }
        if turn.routes.last != route { turn.routes.append(route) }
        if route == "vision_terra" && turn.routes.contains("vision_luna") { turn.escalatedToTerra = true }
        activeTurn = turn
        var event: [String: Any] = [
            "type": "route",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.submitUptime ?? turn.startUptime),
            "route": route,
        ]
        if let detail { event["detail"] = detail }
        writeEvent(event)
    }

    func recordPreparationUsed(ocrReused: Bool = false) {
        guard isRecording, var turn = activeTurn else { return }
        turn.usedPreparation = true
        if ocrReused { turn.reusedOCR = true }
        activeTurn = turn
    }

    func recordApprovalRequested(_ detail: String) {
        guard isRecording, var turn = activeTurn else { return }
        turn.approvalCount += 1
        activeTurn = turn
        writeEvent([
            "type": "approval_requested",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.submitUptime ?? turn.startUptime),
            "reason": SessionRedactor.sanitize(detail),
        ])
    }

    func recordApprovalResolved(allowed: Bool, waitMs: Double) {
        guard isRecording, var turn = activeTurn else { return }
        if !allowed { turn.approvalDenied = true }
        activeTurn = turn
        writeEvent([
            "type": "approval_resolved",
            "turn": turn.id,
            "t_ms": elapsedMs(since: turn.submitUptime ?? turn.startUptime),
            "allowed": allowed,
            "wait_ms": round2(waitMs),
        ])
    }

    func abortDictation(reason: String) {
        guard isRecording, let turn = activeTurn, turn.submitUptime == nil else { return }
        let safeReason = SessionRedactor.sanitize(reason)
        activeTurn = nil
        audio.finishMicFile { [weak self] dur in
            guard let self else { return }
            self.completedTurns += 1
            self.writeEvent([
                "type": "turn_end",
                "turn": turn.id,
                "source": turn.source,
                "mode": turn.mode,
                "focus_bundle": turn.focusBundle,
                "command": SessionRedactor.sanitize(turn.lastPartial),
                "audio_file": turn.audioFile ?? "",
                "audio_duration_s": self.round3(turn.audioDurationSec ?? dur),
                "partial_count": turn.partialCount,
                "self_corrected": turn.selfCorrected,
                "routes": [],
                "used_preparation": false,
                "reused_ocr": false,
                "escalated_to_terra": false,
                "completed_steps": 0,
                "outcome": safeReason,
                "cancelled": true,
                "estimated_usd": 0,
                "cost_label": "$0 API",
            ])
        }
    }

    func finishTurn(
        outcome: String,
        completedSteps: Int,
        times: StepTimes,
        dollars: Double?,
        costLabel: String,
        error: String? = nil,
        cancelled: Bool = false
    ) {
        guard isRecording, let turn = activeTurn else { return }
        activeTurn = nil
        let endUptime = ProcessInfo.processInfo.systemUptime
        let submitUptime = turn.submitUptime ?? turn.startUptime
        let submitToEndMs = max(0, endUptime - submitUptime) * 1000
        let submitToDispatchMs = times.offsets[.dispatch]
        let speechEndToSubmitMs = turn.speechEndUptime.map { max(0, submitUptime - $0) * 1000 }
        let speechEndToDispatchMs: Double? =
            switch (speechEndToSubmitMs, submitToDispatchMs) {
            case (let s?, let d?): s + d
            default: nil
            }
        let speechEndToEndMs = turn.speechEndUptime.map { max(0, endUptime - $0) * 1000 }

        var milestones = [String: Double]()
        for (stage, ms) in times.offsets { milestones[stage.rawValue] = round2(ms) }
        if times.reviewMS > 0 { milestones["review"] = round2(times.reviewMS) }

        completedTurns += 1
        if let dollars { totalUsd += dollars }

        let safeOutcome = SessionRedactor.sanitize(outcome)
        let emit: (Double?, Double?) -> Void = { [weak self] micDur, replyDur in
            guard let self else { return }
            var payload: [String: Any] = [
                "type": "turn_end",
                "turn": turn.id,
                "ended_at": self.iso.string(from: Date()),
                "source": turn.source,
                "mode": turn.mode,
                "focus_bundle": turn.focusBundle,
                "command": turn.command,
                "partial_count": turn.partialCount,
                "self_corrected": turn.selfCorrected,
                "routes": turn.routes,
                "used_preparation": turn.usedPreparation,
                "reused_ocr": turn.reusedOCR,
                "escalated_to_terra": turn.escalatedToTerra,
                "approval_count": turn.approvalCount,
                "approval_denied": turn.approvalDenied,
                "completed_steps": completedSteps,
                "dispatch_recorded": submitToDispatchMs != nil,
                "verification_recorded": times.offsets[.verified] != nil,
                "outcome": safeOutcome,
                "cancelled": cancelled,
                "milestones_ms": milestones,
                "submit_to_end_ms": self.round2(submitToEndMs),
                "cost_label": costLabel,
            ]
            if let file = turn.audioFile { payload["audio_file"] = file }
            if let d = turn.audioDurationSec ?? micDur, d > 0 { payload["audio_duration_s"] = self.round3(d) }
            if let file = turn.replyAudioFile { payload["reply_audio_file"] = file }
            if let d = replyDur, d > 0 { payload["reply_audio_duration_s"] = self.round3(d) }
            if let firstAudio = turn.firstReplyAudioMs { payload["first_reply_audio_ms"] = self.round2(firstAudio) }
            if let trigger = turn.speechEndTrigger { payload["speech_end_trigger"] = trigger }
            if let v = submitToDispatchMs { payload["submit_to_dispatch_ms"] = self.round2(v) }
            if let v = speechEndToSubmitMs { payload["speech_end_to_submit_ms"] = self.round2(v) }
            if let v = speechEndToDispatchMs { payload["speech_end_to_dispatch_ms"] = self.round2(v) }
            if let v = speechEndToEndMs { payload["speech_end_to_end_ms"] = self.round2(v) }
            if let dollars { payload["estimated_usd"] = dollars }
            if let error { payload["error"] = SessionRedactor.sanitize(error) }
            self.writeEvent(payload)
        }

        if turn.replyAudioFile != nil {
            audio.finishReplyFile { replyDur in emit(turn.audioDurationSec, replyDur) }
        } else if turn.audioDurationSec == nil && turn.audioFile != nil {
            audio.finishMicFile { micDur in emit(micDur, nil) }
        } else {
            emit(turn.audioDurationSec, nil)
        }
    }

    // MARK: - Helpers

    private func allocateTurnID() -> Int {
        nextTurnID += 1
        return nextTurnID
    }

    private func elapsedMs(since ref: TimeInterval) -> Double {
        round2(max(0, ProcessInfo.processInfo.systemUptime - ref) * 1000)
    }

    private func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
    private func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

    private func writeEvent(_ payload: [String: Any]) {
        guard let logURL, let line = TraceJSON.line(payload) else { return }
        ioQueue.async {
            guard let fh = try? FileHandle(forWritingTo: logURL) else { return }
            defer { try? fh.close() }
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: line)
        }
    }
}
