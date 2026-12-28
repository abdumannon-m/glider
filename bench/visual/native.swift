import AppKit
import GliderCore

let fixtureID = "app.glider.VisualFixture"
let fixture = Process()
fixture.executableURL = URL(fileURLWithPath: CommandLine.arguments[2])
let localModel = RouterConfig(
    apiKey: "placeholder", model: "test", detailModel: "test",
    baseURL: "http://127.0.0.1:" + CommandLine.arguments[1])
func postToFixture(_ event: CGEvent) {
    guard fixture.isRunning else { return }
    event.postToPid(fixture.processIdentifier)
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        for _ in 0..<50 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == fixture.processIdentifier { break }
            try await Task.sleep(for: .milliseconds(75))
        }
        try await Task.sleep(for: .milliseconds(350))
        guard let focus = Focus(), focus.pid == fixture.processIdentifier, focus.bundle == fixtureID,
            focus.valid(), let window = focus.window, AX.title(window) == "Glider board fixture"
        else {
            throw CaptureError.failed("Fixture not focused")
        }
        let agent = Agent(fixturePID: focus.pid)
        agent.start(listen: false)
        defer { agent.stop() }
        agent.capturer.privateBundleID = fixtureID
        var approvals = 0
        let approval = Task { @MainActor in
            while !Task.isCancelled {
                if let p = agent.pending {
                    let known =
                        p.reason.hasPrefix("Analyze " + fixtureID)
                        || p.reason.hasPrefix("Allow clicks and drags inside this 8 × 8")
                    let drag = p.reason.hasPrefix(fixtureID + " · drag [")
                    if drag { approvals += 1 }
                    agent.answer((known || drag) && focus.valid() && fixture.isRunning)
                }
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        defer { approval.cancel() }
        agent.send(text: "play chess here")
        while agent.phase != .listening {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard approvals == 6, agent.completed == 6, agent.said.contains("Practice sequence complete") else {
            print(agent.timeline.entries.map { $0.label })
            throw CaptureError.failed("After \(agent.completed) inputs: \(agent.said)")
        }
        print("PASS native capture, six process-scoped Mac drags and six delayed opponent responses")
    } catch {
        fputs("Visual check: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
    exit(0)
}
app.run()
