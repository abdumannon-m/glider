// Appended (with bench/FixtureProbe.swift) to a scratch copy of Agent.swift by bench/speech/run.sh.
// Drives Glider's real local path against the benchmark fixture and times each trial from the
// END OF SPEECH in the clip to the moment the asked-for checkbox is in the asked-for state.
//
// Arms:
//   speech  clip -> feeder (on-device recognizer, Glider's end-of-turn rule) -> final text -> agent
//   typed   the clean request text goes straight to the agent at t0 (no speech; agent-only time)
import ApplicationServices

extension Agent {
    static func speechProbe(_ args: [String]) async throws {
        // args: <bin> --speech <fixturePID> <fixtureFile> <jobsDir> <manifest> <repeats> <arms>
        let pid = pid_t(args[2])!
        let fixtureFile = args[3]
        let jobs = URL(fileURLWithPath: args[4])
        let manifestURL = URL(fileURLWithPath: args[5])
        let repeats = Int(args[6])!
        let arms = args[7].split(separator: ",").map(String.init)
        let base = manifestURL.deletingLastPathComponent()
        let clips = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [[String: Any]]
        let fm = FileManager.default
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func fail(_ m: String) -> NSError { NSError(domain: m, code: 1, userInfo: [NSLocalizedDescriptionKey: m]) }
        func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
            var v: CFTypeRef?
            AXUIElementCopyAttributeValue(e, k as CFString, &v)
            return v
        }
        guard AXIsProcessTrusted() else { throw fail("Accessibility is off for the runner") }
        let app = AXUIElementCreateApplication(pid)
        var win: AXUIElement?
        for _ in 0..<60 {
            NSRunningApplication(processIdentifier: pid)?.activate()
            if let w = attr(app, "AXFocusedWindow"), CFGetTypeID(w) == AXUIElementGetTypeID() {
                win = (w as! AXUIElement)
                break
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard let win, attr(win, "AXTitle") as? String == "Glider Fixture Benchmark" else {
            throw fail("Benchmark fixture window not found")
        }
        var boxes: [String: AXUIElement] = [:]
        for c in attr(win, "AXChildren") as? [AXUIElement] ?? []
        where attr(c, "AXRole") as? String == "AXCheckBox" {
            if let t = attr(c, "AXTitle") as? String { boxes[t] = c }
        }
        guard boxes.count == 4 else { throw fail("Expected 4 fixture checkboxes, found \(boxes.count)") }
        func value(_ label: String) -> String {
            (attr(boxes[label]!, "AXValue") as? NSNumber)?.boolValue == true ? "on" : "off"
        }
        func flips() -> Int {
            let s = (try? String(contentsOfFile: fixtureFile, encoding: .utf8)) ?? ""
            return Int(s.split(separator: " ").first ?? "0") ?? 0
        }
        func set(_ label: String, _ want: String) async throws {
            if value(label) != want { AXUIElementPerformAction(boxes[label]!, "AXPress" as CFString) }
            for _ in 0..<100 where value(label) != want { try await Task.sleep(for: .milliseconds(2)) }
            if value(label) != want { throw fail("Could not prepare \(label)") }
        }

        let agent = Agent(fixturePID: pid)
        guard agent.mode == .local else { throw fail("Runner must stay offline") }
        agent.start()
        defer { agent.stop() }
        // Untimed warm-up: the very first command in a fresh agent failed in a pilot run
        // ("target changed" / "control moved") while the window index settled.
        for want in ["on", "off"] {
            NSRunningApplication(processIdentifier: pid)?.activate()
            agent.send(text: "Turn \(want) Preview mode")
            try await Task.sleep(for: .milliseconds(600))
        }
        try await set("Preview mode", "off")
        print("arm,clip,kind,repeat,heard,locale,endpoint_ms,text_ms,first_change_ms,correct_ms,"
              + "completed,flips,wrong_actions,recovered,asked,said,cost_usd,error")
        fflush(stdout)
        var job = 0
        for rep in 0..<repeats {
            // Same order for every arm within a repeat; a different order each repeat.
            let order = clips.indices.sorted { ($0 * 7919 + rep * 104729) % 9973 < ($1 * 7919 + rep * 104729) % 9973 }
            for i in order {
                let clip = clips[i]
                let id = clip["id"] as! String
                let kind = clip["kind"] as! String
                let target = clip["target"] as! String
                let want = clip["want"] as! String
                let opposite = want == "on" ? "off" : "on"
                for arm in arms {
                    NSRunningApplication(processIdentifier: pid)?.activate()
                    for _ in 0..<50 where NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    try await set(target, opposite)
                    if let decoy = clip["decoy"] as? String { try await set(decoy, opposite) }
                    for _ in 0..<500 where !(agent.phase == .listening || agent.phase == .idle) {
                        try await Task.sleep(for: .milliseconds(2))
                    }
                    try await Task.sleep(for: .milliseconds(60))
                    let before = flips()
                    let snapshot = Dictionary(uniqueKeysWithValues: boxes.keys.map { ($0, value($0)) })
                    var heard = "", locale = "", error = ""
                    var t0 = now(), tText: Double? = nil, tEndpoint: Double? = nil
                    if arm == "speech" {
                        job += 1
                        let wav = base.appendingPathComponent(clip["wav"] as! String).path
                        let spec: [String: Any] = ["id": id, "wav": wav, "speech_end_s": clip["speech_end_s"]!]
                        let data = try JSONSerialization.data(withJSONObject: spec)
                        let name = String(format: "job-%06d.json", job)
                        try data.write(to: jobs.appendingPathComponent("." + name))
                        try fm.moveItem(at: jobs.appendingPathComponent("." + name), to: jobs.appendingPathComponent(name))
                        let resultURL = jobs.appendingPathComponent(name.replacingOccurrences(of: "job-", with: "result-"))
                        let deadline = now() + 20
                        var result: [String: Any]?
                        while result == nil && now() < deadline {
                            if let d = try? Data(contentsOf: resultURL) {
                                result = try JSONSerialization.jsonObject(with: d) as? [String: Any]
                            } else { try await Task.sleep(for: .milliseconds(1)) }
                        }
                        guard let result else { throw fail("Speech feeder did not answer for \(id)") }
                        try? fm.removeItem(at: resultURL)
                        heard = result["text"] as? String ?? ""
                        locale = result["locale"] as? String ?? ""
                        error = result["error"] as? String ?? ""
                        t0 = result["t_speech_end"] as? Double ?? now()
                        tEndpoint = result["t_endpoint"] as? Double
                        tText = result["t_final"] as? Double
                        if !heard.isEmpty { agent.send(text: heard) }
                    } else {
                        heard = "Turn \(want) \(target)"
                        t0 = now()
                        tText = t0
                        agent.send(text: heard)
                    }
                    // Watch the fixture until the target is right and Glider has settled, or 3 s pass.
                    var firstChange: Double?, correctAt: Double?
                    let watchEnd = now() + 3
                    var settledSince: Double?
                    while now() < watchEnd {
                        let t = now()
                        if firstChange == nil, boxes.keys.contains(where: { value($0) != snapshot[$0] }) { firstChange = t }
                        if correctAt == nil, value(target) == want { correctAt = t }
                        let idle = agent.phase == .listening || agent.phase == .needsYou || agent.phase == .idle
                            || agent.phase == .paused
                        if idle && (correctAt != nil || heard.isEmpty || agent.pending != nil || t - t0 > 0.4) {
                            settledSince = settledSince ?? t
                            if t - settledSince! > 0.15 { break }
                        } else { settledSince = nil }
                        try await Task.sleep(for: .milliseconds(1))
                    }
                    let asked = agent.pending != nil || agent.phase == .needsYou
                    let completed = value(target) == want
                    let n = flips() - before
                    let wrong = max(0, n - (completed ? 1 : 0))
                    let said = agent.said.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\n", with: " ")
                    let cost = agent.lastCost == "$0 API" || agent.lastCost.isEmpty ? "0" : ""
                    func ms(_ t: Double?) -> String { t.map { String(format: "%.1f", ($0 - t0) * 1000) } ?? "" }
                    let row = [arm, id, kind, String(rep), "\"\(heard)\"", locale, ms(tEndpoint), ms(tText),
                               ms(firstChange), ms(correctAt), String(completed), String(n), String(wrong),
                               String(wrong > 0 && completed), String(asked), "\"\(said)\"", cost,
                               "\"\(error)\""]
                    print(row.joined(separator: ","))
                    fflush(stdout)
                    if asked { agent.stop(); agent.start() }
                    // Keep a wrong flip on a decoy from leaking into the next trial's start state.
                    for (label, v) in snapshot where value(label) != v && label != target { try await set(label, v) }
                }
            }
        }
    }
}
