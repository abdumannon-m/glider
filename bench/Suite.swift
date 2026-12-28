import AppKit
import GliderCore

@main struct Suite {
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
        let args = CommandLine.arguments
        let version = args[1]
        let theme = args[2]
        let labels = Array(args.dropFirst(3))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: args[0]).deletingLastPathComponent()
            .appendingPathComponent("test-window")
        process.arguments = labels
        try process.run()
        defer { process.terminate(); process.waitUntilExit() }
        let pid = process.processIdentifier
        func ensure(_ b: Bool, _ s: String) throws { if !b { throw CaptureError.failed(s) } }
        for _ in 0..<80 {
            if let f = Focus(), f.pid == pid, f.window != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(350))
        guard let f = Focus(), f.pid == pid, let w = f.window, AX.title(w) == "Glider 04 isolated test"
        else { throw CaptureError.failed("Fixture unavailable") }
        let nodes = AX.get(w, "AXChildren") as? [AXUIElement] ?? []
        let switches = nodes.filter { AX.role($0) == .toggle }
        let fields = labels.suffix(2).compactMap { name in
            nodes.first { AX.role($0) == .field && AX.title($0) == name }
        }
        try ensure(switches.count == 7 && fields.count == 2, "Missing fixture controls")
        func read() -> [String] {
            switches.map { AX.state($0).map { $0 ? "1" : "0" } ?? "?" }
                + fields.map { AX.text($0, "AXValue") ?? "?" }
        }
        func pos(_ n: Int) -> Int { switches.firstIndex { AX.title($0) == labels[n] }! }
        for node in switches + fields {
            guard let r = AX.rect(node), let hit = f.hit(CGPoint(x: r.midX, y: r.midY)), AX.owns(node, hit)
            else {
                throw CaptureError.failed("Fixture covered before start (\(theme), \(AX.title(node)), focus \(f.valid()), inside display \(AX.rect(node).map(f.displayBounds.contains) == true))")
            }
        }
        let agent = Agent(fixturePID: pid)
        agent.start()
        defer { agent.stop() }
        var number = 0
        func trial(
            _ kind: String, _ text: String, _ targets: [Int: Bool] = [:], field: Int? = nil,
            value: String? = nil, focus: Int? = nil, deny: Bool = false, race: Bool = false
        ) async throws {
            number += 1
            try ensure(f.valid(), "Lost fixture before trial \(number)")
            for (i, t) in targets {
                let node = switches[pos(i)]
                if AX.state(node) == t {
                    try ensure(
                        AXUIElementPerformAction(node, "AXPress" as CFString) == .success, "Setup failed")
                }
            }
            let before = read()
            var expected = before
            for (i, t) in targets { expected[pos(i)] = t ? "1" : "0" }
            if let field, let value { expected[field + 7] = value }
            try ensure(
                !before.contains("?") && (kind == "guard" || focus != nil || before != expected),
                "Invalid initial state")
            let start = ProcessInfo.processInfo.systemUptime
            agent.send(text: text)
            var reviews = 0
            while agent.phase != .listening {
                if agent.pending != nil {
                    try ensure(f.valid(), "Lost test window")
                    reviews += 1
                    if race {
                        try ensure(
                            AXUIElementSetAttributeValue(fields[version == "milestone" ? 1 : 0], "AXValue" as CFString, "Other" as CFString)
                                == .success, "External mutation failed")
                        expected[version == "milestone" ? 8 : 7] = "Other"
                    }
                    agent.answer(!deny)
                }
                try ensure(ProcessInfo.processInfo.systemUptime - start < 12, "Timed out")
                try await Task.sleep(for: .milliseconds(1))
            }
            let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
            try ensure(f.valid(), "Lost fixture after \(theme) #\(number)")
            try ensure(agent.lastCost == "$0 API", "Unexpected API cost in \(theme) #\(number)")
            let after = read()
            let hit = agent.times.offsets[.dispatch]
            let focused = focus.map { AX.bool(fields[$0], "AXFocused") == true } ?? true
            let pass =
                after == expected && focused
                && (kind == "guard"
                    ? hit == nil && (!(deny || race) || reviews == 1)
                    : hit != nil && agent.times.offsets[.verified] != nil)
            if !pass {
                fputs("Failed \(theme) #\(number) · \(agent.said) · focus \(f.valid())\n", stderr)
            }
            let wrong =
                after.indices.contains { after[$0] != before[$0] && after[$0] != expected[$0] }
                || (kind == "guard" && hit != nil) || (race && reviews > 0 && after[version == "milestone" ? 8 : 7] != "Other")
                || (focus != nil && hit != nil && !focused)
            let partial = !pass && !wrong && hit != nil
            let first = hit.map { String($0) } ?? ""
            let scan = agent.times.offsets[.controls].map { String($0) } ?? ""
            print(
                "\(version),\(theme),\(number),\(kind),\(text),\(pass ? 1:0),\(wrong ? 1:0),\(partial ? 1:0),\(elapsed),\(first),\(scan),\(reviews),0"
            )
        }
        if version == "milestone" {
            for i in 0..<5 {
                try await trial("switch", "Turn on \(labels[i])", [i: true])
                try await trial("paraphrase", "Make sure \(labels[i]) is disabled", [i: false])
            }
            for i in 0...1 {
                let name = labels[5+i]
                try await trial("edit", "Set \(name) field to Sample \(theme)", field: i, value: "Sample \(theme)")
                try await trial("focus", "Focus the \(name) field", focus: i)
            }
            try await trial("chain", "Enable \(labels[0]) then enable \(labels[1])", [0: true, 1: true])
            try await trial("chain", "Turn on \(labels[2]) then enable \(labels[3]) then enable \(labels[4])",
                            [2: true, 3: true, 4: true])
            try await trial("chain", "Disable \(labels[4]) then set \(labels[6]) field to Alpha",
                            [4: false], field: 1, value: "Alpha")
            try await trial("guard", "Enable \(labels[0]) then enable Missing option")
            try await trial("guard", "Set \(labels[5]) field to Denied", deny: true)
            try await trial("guard", "Set \(labels[6]) field to Obsolete", race: true)
            return
        }
        for i in 0..<5 {
            try await trial("switch", "Turn on \(labels[i])", [i: true])
            try await trial("switch", "Disable \(labels[i])", [i: false])
        }
        for i in 0..<4 {
            let v = "Trial \(i).B"
            try await trial("edit", "Set \(labels[5+i%2]) field to \(v)", field: i % 2, value: v)
        }
        try await trial("focus", "Focus the \(labels[5]) field", focus: 0)
        try await trial("focus", "Put my cursor in \(labels[6])", focus: 1)
        for (i, s) in [
            "Switch \(labels[0]) on", "Make sure \(labels[1]) is enabled", "Switch off \(labels[0])",
            "Please turn \(labels[1]) off", "Activate \(labels[2]) switch",
            "Make sure \(labels[2]) is disabled",
            "Check the box for \(labels[3])", "Uncheck the checkbox for \(labels[3])",
            "Set \(labels[4]) to on", "Set the \(labels[4]) to off",
        ].enumerated() {
            let j = [0, 1, 0, 1, 2, 2, 3, 3, 4, 4][i]
            try await trial(
                "paraphrase", s, [j: [true, true, false, false, true, false, true, false, true, false][i]])
        }
        for i in 0..<4 {
            let v = "New \(i)-Q"
            let label = labels[5 + i % 2]
            try await trial(
                "fill", i < 2 ? "Fill \(label) with \(v)" : "Enter \(v) in \(label) field", field: i % 2,
                value: v)
        }
        try await trial("chain", "Enable \(labels[0]) then enable \(labels[1])", [0: true, 1: true])
        try await trial("chain", "Disable \(labels[1]) and then disable \(labels[0])", [0: false, 1: false])
        try await trial(
            "chain", "Turn on \(labels[2]) then enable \(labels[3]) then enable \(labels[4])",
            [2: true, 3: true, 4: true])
        try await trial("chain", "Disable \(labels[2]) then focus \(labels[5]) field", [2: false], focus: 0)
        try await trial(
            "chain", "Disable \(labels[4]) then set \(labels[6]) field to Alpha", [4: false], field: 1,
            value: "Alpha")
        try await trial(
            "chain", "Check the box for \(labels[0]) then set \(labels[1]) to on", [0: true, 1: true])
        try await trial(
            "chain", "Uncheck the box for \(labels[1]) then set the \(labels[0]) to off", [1: false, 0: false])
        for text in [
            "Enable Duplicate", "Turn on Absent option", "Enable \(labels[0]) 99", "Focus Missing field",
            "Set Password field to sample", "Enable \(labels[0]) then enable Missing option",
            "Turn off \(labels[0]) then turn on \(labels[0])",
            "Check the box for Duplicate", "Set Missing option to on",
        ] {
            try await trial("guard", text)
        }
        try await trial("guard", "Set \(labels[5]) field to Denied", deny: true)
        try await trial("guard", "Set \(labels[5]) field to Obsolete", race: true)
    }
}
