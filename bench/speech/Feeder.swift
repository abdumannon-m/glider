// Glider Speech Bench feeder: plays recorded WAV clips into Apple's on-device speech
// recognizer at real-time pace and reports, with system-uptime timestamps, when the
// speech really ended, when the end-of-turn check fired, and when the final text arrived.
//
// It runs as its own small app bundle because macOS only grants Speech Recognition to
// an app with a usage description. It talks to the test runner through files in a jobs
// folder: job-N.json in, result-N.json out. Compiled together with GliderCore's sources so
// the end-of-turn rule (SpeechEndpoint) is exactly the one Glider's Dictation uses.
import AVFoundation
import Foundation
import Speech

let jobs = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/tmp/glider-speech-jobs")
let fm = FileManager.default
let contextual = SpeechEndpoint.contextStrings
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func write(_ name: String, _ object: Any) {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    let tmp = jobs.appendingPathComponent(".\(name).tmp")
    try! data.write(to: tmp)
    _ = try? fm.removeItem(at: jobs.appendingPathComponent(name))
    try! fm.moveItem(at: tmp, to: jobs.appendingPathComponent(name))
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var _hasWords = false, _text: String?, _final: Double?, _firstWords: Double?, _error: String?
    func update(text: String?, final: Bool, error: Error?) {
        lock.lock(); defer { lock.unlock() }
        let t = now()
        if let text, !text.isEmpty {
            _hasWords = true
            if _firstWords == nil { _firstWords = t }
            _text = text
        }
        if (final || error != nil) && _final == nil {
            _final = t
            if let error { _error = error.localizedDescription }
        }
    }
    var hasWords: Bool { lock.lock(); defer { lock.unlock() }; return _hasWords }
    var snapshot: (String?, Double?, Double?, String?) {
        lock.lock(); defer { lock.unlock() }; return (_text, _final, _firstWords, _error)
    }
}

func recognizer() -> SFSpeechRecognizer? {
    if let r = SFSpeechRecognizer(), r.supportsOnDeviceRecognition { return r }  // Glider's choice
    if let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), r.supportsOnDeviceRecognition { return r }
    return nil
}

func run(job: [String: Any]) -> [String: Any] {
    let id = job["id"] as! String
    var out: [String: Any] = ["id": id]
    guard let r = recognizer() else { out["error"] = "no on-device recognizer"; return out }
    out["locale"] = r.locale.identifier
    let url = URL(fileURLWithPath: job["wav"] as! String)
    guard let file = try? AVAudioFile(forReading: url),
        let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
        (try? file.read(into: all)) != nil, let src = all.floatChannelData?[0]
    else { out["error"] = "cannot read \(url.path)"; return out }
    let format = file.processingFormat
    let rate = format.sampleRate
    let total = Int(all.frameLength)
    let chunk = 1024  // same buffer size as Dictation's microphone tap
    let box = Box()
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.contextualStrings = contextual
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    r.queue = OperationQueue()
    let task = r.recognitionTask(with: request) { response, error in
        box.update(text: response?.bestTranscription.formattedString, final: response?.isFinal == true, error: error)
    }
    var endpoint = SpeechEndpoint(quietThreshold: 0.46)
    var sent = 0
    var endpointAt: Double?
    let start = now()
    out["t_play"] = start
    out["t_speech_end"] = start + (job["speech_end_s"] as! Double)
    // Real-time pace: chunk k goes in when its audio would have finished arriving from a mic.
    // After the clip ends, keep feeding silence until the end-of-turn rule fires (max 5 s).
    while endpointAt == nil && sent < total + Int(5 * rate) {
        let n = chunk
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { break }
        buf.frameLength = AVAudioFrameCount(n)
        let dst = buf.floatChannelData![0]
        var energy = 0.0
        for i in 0..<n {
            let x = sent + i < total ? src[sent + i] : 0
            dst[i] = x
            energy += Double(x) * Double(x)
        }
        sent += n
        let due = start + Double(sent) / rate
        let wait = due - now()
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        request.append(buf)
        if endpoint.observe(power: energy / Double(n), duration: Double(n) / rate, hasWords: box.hasWords,
                            incomplete: SpeechEndpoint.isIncomplete(box.snapshot.0 ?? "")) {
            endpointAt = now()
        }
    }
    request.endAudio()
    out["t_endpoint"] = endpointAt ?? NSNull()
    let deadline = now() + 6
    while box.snapshot.1 == nil && now() < deadline { Thread.sleep(forTimeInterval: 0.001) }
    task.cancel()
    let (text, final, firstWords, error) = box.snapshot
    out["text"] = text ?? ""
    out["t_final"] = final ?? NSNull()
    out["t_first_words"] = firstWords ?? NSNull()
    if let error { out["error"] = error }
    return out
}

try? fm.createDirectory(at: jobs, withIntermediateDirectories: true)
SFSpeechRecognizer.requestAuthorization { status in
    let names: [SFSpeechRecognizerAuthorizationStatus: String] = [
        .authorized: "authorized", .denied: "denied", .restricted: "restricted", .notDetermined: "notDetermined"]
    write("status.json", ["status": names[status] ?? "unknown", "on_device": recognizer() != nil])
    guard status == .authorized else { exit(3) }
    DispatchQueue.global(qos: .userInteractive).async {
        while true {
            if fm.fileExists(atPath: jobs.appendingPathComponent("quit").path) { exit(0) }
            let names = (try? fm.contentsOfDirectory(atPath: jobs.path)) ?? []
            for name in names.sorted() where name.hasPrefix("job-") && name.hasSuffix(".json") {
                let url = jobs.appendingPathComponent(name)
                guard let data = try? Data(contentsOf: url),
                    let job = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { continue }
                try? fm.removeItem(at: url)
                write(name.replacingOccurrences(of: "job-", with: "result-"), run(job: job))
            }
            Thread.sleep(forTimeInterval: 0.001)
        }
    }
}
RunLoop.main.run()
