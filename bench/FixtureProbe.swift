// Appended to a scratch copy of Agent.swift to exercise the actual private action code.
import ApplicationServices

extension Agent {
    static func probe(_ args: [String]) async throws {
        let pid = pid_t(args[2])!
        let path = args[3]
        let app = AXUIElementCreateApplication(pid)
        func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(e, k as CFString, &value)
            return value
        }
        func ensure(_ ok: Bool, _ message: String) throws {
            if !ok { throw NSError(domain: message, code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        try ensure(AXIsProcessTrusted(), "Accessibility unavailable")
        for _ in 0..<50 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                attr(app, "AXFocusedWindow") != nil
            {
                break
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard let w = attr(app, "AXFocusedWindow") else {
            try ensure(false, "No fixture focus")
            return
        }
        let win = w as! AXUIElement
        try ensure(attr(win, "AXTitle") as? String == "Glider Fixture Benchmark", "Unexpected window")
        let controls = attr(win, "AXChildren") as? [AXUIElement] ?? []
        let labels = ["Preview mode", "Preview limits", "Show annotations", "Show annotation count"]
        #if BASELINE
            let agent = Agent()
            agent.overlay.rebuild()
        #else
            let agent = Agent(fixturePID: pid)
            try ensure(agent.mode == .local, "Runner must stay offline")
            agent.start()
            defer { agent.stop() }
        #endif
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let m = ScreenMapping(
            displayX: bounds.minX, displayY: bounds.minY, displayWidth: bounds.width,
            displayHeight: bounds.height, imageWidth: 1280,
            imageHeight: Int((bounds.height * 1280 / bounds.width).rounded()))
        print("trial,label,expected,actual,ms,file_verified,agent_verified")
        for trial in 0..<24 {
            #if !BASELINE
                try ensure(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, "User took over")
            #endif
            let label = labels[trial % 4]
            guard let node = controls.first(where: { attr($0, "AXTitle") as? String == label }) else {
                try ensure(false, "Missing fixture control")
                return
            }
            let want = (trial / 4) % 2 == 0 ? "on" : "off"
            var origin = CGPoint.zero
            AXValueGetValue(attr(node, "AXPosition") as! AXValue, .cgPoint, &origin)
            let x = origin.x + 9
            let y = origin.y + 15
            let px = m.toImage(screenX: x, screenY: y)
            let start = DispatchTime.now().uptimeNanoseconds
            var verified = false
            #if BASELINE
                let call = try Tools.parse(
                    name: "click", argumentsJSON: "{\"x\":\(Int(px.x)),\"y\":\(Int(px.y))}", mapping: m)
                try await agent.perform(call.action, mapping: m)
            #else
                agent.send(text: "Turn \(want) \(label)")
                for _ in 0..<2000 {
                    if agent.phase == .listening || agent.phase == .needsYou { break }
                    try await Task.sleep(for: .milliseconds(1))
                }
                verified = agent.said.hasPrefix("Verified ")
                if !verified {
                    fputs("Task failed: \(agent.said), \(String(describing:agent.pending?.reason))\n", stderr)
                }
            #endif
            let actual = ((attr(node, "AXValue") as? NSNumber)?.boolValue == true) ? "on" : "off"
            let file = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let ok = file == "\(trial+1) \(label) \(want)" && actual == want
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            print("\(trial),\(label),\(want),\(actual),\(ms),\(ok),\(verified)")
            fflush(stdout)
            try ensure(ok, "Fixture mismatch: \(file)")
        }
        #if !BASELINE
            try ensure(agent.lastCost == "$0 API", "Unexpected charge")
            let last = try String(contentsOfFile: path, encoding: .utf8)
            agent.send(text: "Turn off Preview mode")
            try await Task.sleep(for: .milliseconds(300))
            try ensure(agent.said.contains("already"), "No-op verification missing")
            agent.send(text: "Turn on Preview mode")
            agent.personTookOver()
            try await Task.sleep(for: .milliseconds(150))
            try ensure(agent.phase == .paused, "Missing takeover")
            agent.send(text: "Turn on Preview mode")
            agent.stop()
            try await Task.sleep(for: .milliseconds(200))
            let after = try String(contentsOfFile: path, encoding: .utf8)
            try ensure(last == after, "Stop or no-op changed state")
            agent.start()
            agent.send(text: "Click Delete sample")
            for _ in 0..<100 where agent.pending == nil { try await Task.sleep(for: .milliseconds(10)) }
            try ensure(agent.pending != nil, "Expected review of delete")
            agent.stop()
            agent.answer(true)
            try await Task.sleep(for: .milliseconds(80))
            let final = try String(contentsOfFile: path, encoding: .utf8)
            try ensure(last == final, "Stale approval changed fixture")
            agent.start()
            agent.send(text: "Where is Preview limits?")
            try await Task.sleep(for: .milliseconds(250))
            try ensure(agent.said.contains("Found Preview limits"), "Pointing failed")
            if ScreenCapturer.hasPermission, let f = Focus(), f.pid == pid {
                let frame = try await agent.capturer.capture().crop(f.bounds)
                try ensure(frame.mapping.imageWidth < 1280 && frame.jpeg != nil, "Window crop failed")
                let labels = try LocalVision.read(frame)
                try ensure(!labels.isEmpty, "Fixture OCR failed")
                fputs("Window crop and on-device OCR passed.\n", stderr)
            }
            fputs("Passed no-op, takeover, stop, stale approval and pointing checks.\n", stderr)
        #endif
    }
}

// A process-scoped adapter for the original executor. Only convert mouse-up at
// an actual checkbox in our fixture into a press. Never move the user's mouse.
func fixtureEvent(_ event: CGEvent) {
    guard event.type == .leftMouseUp else { return }
    let pid = pid_t(CommandLine.arguments[2])!
    let p = event.location
    // Use the fixture's own control rectangles. Global hit testing can see unrelated overlays.
    func attr(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(node, key as CFString, &value)
        return value
    }
    let app = AXUIElementCreateApplication(pid)
    guard let windows = attr(app, "AXWindows") as? [AXUIElement],
        let win = windows.first(where: { attr($0, "AXTitle") as? String == "Glider Fixture Benchmark" }),
        let children = attr(win, "AXChildren") as? [AXUIElement]
    else { return }
    let matching = children.filter { node in
        guard attr(node, "AXRole") as? String == "AXCheckBox",
            let origin = attr(node, "AXPosition"), let size = attr(node, "AXSize")
        else { return false }
        var point = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(origin as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: point, size: extent).contains(p)
    }
    if matching.count == 1 { AXUIElementPerformAction(matching[0], "AXPress" as CFString) }
}
