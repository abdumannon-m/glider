import AppKit
import GliderCore

/// End-to-end check of aiming and clicking against the fixture window (never a real app).
enum SelfTest {
    @MainActor static func run(resultFile: String) async -> Int32 {
        func say(_ s: String) {
            print("selftest: \(s)")
            fflush(stdout)
            // Also leave the verdict in a file: when launched with `open`, stdout goes nowhere visible.
            try? (s + "\n").write(toFile: resultFile + ".verdict", atomically: true, encoding: .utf8)
        }
        guard InputExecutor.hasPermission else {
            say("FAIL - Accessibility is off for this app, so clicks cannot be sent. Turn it on and run again.")
            return 2
        }
        let list =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        guard
            let info = list.first(where: {
                ($0[kCGWindowName as String] as? String)?.hasPrefix("Glider Fixture") == true
            }),
            let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
            let win = CGRect(dictionaryRepresentation: boundsDict)
        else {
            say(
                "FAIL - the fixture window is not on screen (or Screen Recording is off, which hides window titles)."
            )
            return 3
        }
        // The fixture's button is centred in its window, 28 pt below the middle to clear the title bar.
        let target = CGPoint(x: win.midX, y: win.midY + 14)

        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(target, 1, &id, &count)
        let b = CGDisplayBounds(count > 0 ? id : CGMainDisplayID())
        let (w, h) = ScreenMapping.imageSize(displayWidth: b.width, displayHeight: b.height, maxSide: 1280)
        let mapping = ScreenMapping(
            displayX: b.minX, displayY: b.minY, displayWidth: b.width, displayHeight: b.height, imageWidth: w,
            imageHeight: h)
        let px = mapping.toImage(screenX: target.x, screenY: target.y)

        // Go through the same parser and safety check the model's calls go through.
        let args = "{\"x\": \(Int(px.x)), \"y\": \(Int(px.y))}"
        let call: ParsedCall
        do { call = try Tools.parse(name: "click", argumentsJSON: args, mapping: mapping) } catch {
            say("FAIL - parser rejected \(args): \(error)")
            return 4
        }
        guard case .click(let x, let y, let button, let n) = call.action else { return 4 }
        let screen = mapping.toScreen(imageX: x, imageY: y)
        try? FileManager.default.removeItem(atPath: resultFile)
        let p = CGPoint(x: screen.x, y: screen.y)
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t else { return 4 }
        do {
            try await InputExecutor().click(at: p, button: button, count: n) {
                var owner: pid_t = 0
                guard let hit = AX.hit(p), AXUIElementGetPid(hit, &owner) == .success else { return false }
                return owner == pid && AX.title(hit) == "Press me"
            }
        } catch {
            say("Fixture no longer visible.")
            return 4
        }

        for _ in 0..<30 {
            if let text = try? String(contentsOfFile: resultFile, encoding: .utf8) {
                say(
                    "PASS - fixture reports: \(text.trimmingCharacters(in: .whitespacesAndNewlines)); aimed at picture \(Int(x)),\(Int(y)) -> screen \(Int(screen.x)),\(Int(screen.y))"
                )
                return 0
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        say(
            "FAIL - clicked at screen \(Int(screen.x)),\(Int(screen.y)) but the fixture button was not pressed."
        )
        return 5
    }
}
