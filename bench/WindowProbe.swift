import AppKit
import GliderCore

@main
struct Probe {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                fputs(error.localizedDescription + "\n", stderr)
                exit(1)
            }
        }
        app.run()
    }
    @MainActor static func run() async throws {
        func ensure(_ ok: Bool, _ reason: String) throws {
            if !ok { throw CaptureError.failed(reason) }
        }
        let pid = pid_t(CommandLine.arguments[1])!
        for _ in 0..<50 {
            if let f = Focus(), f.pid == pid, f.window != nil { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard let f = Focus(), f.pid == pid, let window = f.window, AX.title(window) == "Glider Window Probe"
        else {
            throw CaptureError.failed("Fixture not focused")
        }
        let agent = Agent(fixturePID: pid)
        agent.start()
        defer { agent.stop() }
        func waitForResult() async throws {
            for _ in 0..<500 where agent.phase != .listening && agent.pending == nil {
                try await Task.sleep(for: .milliseconds(3))
            }
            try ensure(f.valid(), "Fixture lost focus")
            try ensure(agent.phase == .listening || agent.pending != nil, "Response timeout")
        }
        func command(_ s: String, _ verify: String, allow: Bool? = nil) async throws {
            agent.send(text: s)
            try await waitForResult()
            if let allow {
                try ensure(agent.pending != nil, "Expected approval for \(s), got \(agent.said)")
                agent.answer(allow)
                try await waitForResult()
            }
            try ensure(
                agent.said.localizedCaseInsensitiveContains(verify) && agent.lastCost == "$0 API",
                "Unexpected reply: \(agent.said)")
            print("PASS \(verify) | \(agent.times.summary)")
        }
        try await command("List controls", "controls")
        guard let list = agent.listing,
            let idx = list.controls.firstIndex(where: { $0.item.label == "Preview mode" }),
            let field = list.controls.first(where: { $0.item.role == .field })
        else { throw CaptureError.failed("Missing controls") }
        try await command("Point at control \(idx+1)", "Found Preview")
        try await command("Click control \(idx+1)", "Verified Preview", allow: true)
        try ensure(AX.state(list.controls[idx].node) == true, "Switch unchanged")
        try await command("What changed?", "Preview mode on")
        try await command("Turn off Preview mode", "Verified Preview")
        try await command("Click control \(idx+1)", "expired")
        try ensure(AX.state(list.controls[idx].node) == false, "Stale index activated")
        try await command("Set Project field to Rejected", "Declined", allow: false)
        try ensure(AX.text(field.node, "AXValue") == "Initial", "Decline mutated the field")
        try await command("Set Project field to April v2.1", "Verified Project", allow: true)
        try ensure(AX.text(field.node, "AXValue") == "April v2.1", "Value mismatch")
        try await command("Set Project field to April v2.1", "already matches")
        agent.send(text: "Set Project field to Stale")
        try await waitForResult()
        try ensure(agent.pending != nil && f.valid(), "No pending edit")
        try ensure(
            AXUIElementSetAttributeValue(field.node, "AXValue" as CFString, "External edit" as CFString)
                == .success, "Fixture mutation failed")
        agent.answer(true)
        try await waitForResult()
        try ensure(
            agent.said.contains("changed during review") && AX.text(field.node, "AXValue") == "External edit",
            "Stale approval accepted")
        print("PASS concurrent edit preserved")
        try ensure(!agent.activity.joined().contains("April"), "Activity leaked text")
        agent.stop()
        try ensure(agent.listing == nil && agent.listedControls.isEmpty, "Listing survived stop")
        print("PASS no saved field text in Activity and listing cleared on stop")
        guard ScreenCapturer.hasPermission else {
            print("Frame timings skipped")
            return
        }
        let clock = ContinuousClock()
        let display = ScreenCapturer()
        defer { display.stop() }
        for i in 0..<10 {
            try ensure(AX.rect(window) == f.bounds && f.bounds != nil, "Lost fixture")
            // Cold = no running stream. Warm = a stream started during simulated speech.
            for warm in (i % 2 == 0 ? [false, true] : [true, false]) {
                display.stop()
                try await Task.sleep(for: .milliseconds(60))
                if warm {
                    _ = try await display.capture()
                    try await Task.sleep(for: .milliseconds(300))
                }
                let t = clock.now
                let crop = try await display.capture().crop(f.bounds)
                let jpeg = crop.jpeg
                let elapsed = (clock.now - t).components
                try ensure(AX.rect(window) == f.bounds && crop.display == f.display, "Fixture moved to another display")
                try ensure(jpeg != nil && crop.mapping.imageWidth < 1280, "Missing cropped frame")
                let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
                print("FRAME,\(i),\(warm ? "primed" : "cold"),\(ms)")
            }
        }
    }
}
