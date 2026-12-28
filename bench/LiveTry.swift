// Live check in the real Safari: sends typed commands through the shipped Agent and reads the page's own address
// to decide whether each one worked. Works in new tabs and closes only those. Stops as soon as you touch the mouse.
import AppKit
import GliderCore

@main struct LiveTry {
    @MainActor static var agent: Agent!
    @MainActor static var rows: [(command: String, ms: Double, ok: Bool, note: String)] = []

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await run() } catch { print("STOPPED: \(error.localizedDescription)") }
            await cleanUp()
            report()
            exit(rows.allSatisfy(\.ok) ? 0 : 1)
        }
        app.run()
    }

    struct Stop: LocalizedError {
        let why: String
        var errorDescription: String? { why }
    }

    @MainActor static var safari: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first
    }
    @MainActor static var page: URL? { safari.flatMap { PageReader(pid: $0.processIdentifier)?.url } }
    @MainActor static func tabTitles() async -> [String]? {
        guard let focus = Focus(), focus.bundle == "com.apple.Safari" else { return nil }
        return await Task.detached { ControlIndex.scan(focus, scope: .browser) }.value.controls
            .filter { $0.item.role == .tab }.map(\.item.label)
    }
    @MainActor static func tabCount() async -> Int { await tabTitles()?.count ?? -1 }
    @MainActor static var calculator: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.calculator").first { !$0.isTerminated }
    }

    /// Sends one typed command, waits for Glider to say it is finished, then up to `patience` for the page to agree.
    @MainActor static func say(
        _ command: String, patience: Double = 6, limit: Double = 25, _ worked: @MainActor () async -> Bool
    ) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        func ms() -> Double { (ProcessInfo.processInfo.systemUptime - start) * 1000 }
        agent.send(text: command)
        var quiet = 0
        while quiet < 4 {
            try await Task.sleep(for: .milliseconds(15))
            if agent.phase == .paused { throw Stop(why: "the mouse or keyboard was used during “\(command)”") }
            if agent.pending != nil { throw Stop(why: "“\(command)” asked for approval") }
            quiet = agent.phase == .listening && agent.queuedCount == 0 ? quiet + 1 : 0
            if ms() > limit * 1000 { throw Stop(why: "“\(command)” took over \(Int(limit)) s") }
        }
        let finished = ms() - 60
        var ok = await worked()
        while !ok, ms() - finished < patience * 1000 {
            try await Task.sleep(for: .milliseconds(40))
            ok = await worked()
        }
        rows.append((command, finished, ok, "\(agent.said.prefix(70)) | seen on screen after \(Int(ms())) ms"))
        print("\(ok ? "ok  " : "FAIL") \(Int(finished)) ms  \(command)  →  \(rows.last!.note)")
        fflush(stdout)
        try await Task.sleep(for: .milliseconds(350))
    }

    @MainActor static var tabsBefore = -1

    @MainActor static func run() async throws {
        guard AXIsProcessTrusted() else { throw Stop(why: "Accessibility is off for the program running this") }
        guard safari != nil else { throw Stop(why: "open Safari first") }
        agent = Agent()
        agent.micOn = false
        agent.mode = .local
        func onYouTube(_ path: String) -> Bool { page?.host?.hasSuffix("youtube.com") == true && page?.path == path }

        try await say("open Safari") { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Safari" }
        let yours = await tabTitles() ?? []
        tabsBefore = yours.count
        try await say("open a new tab") { await tabCount() > max(1, tabsBefore) - (tabsBefore <= 0 ? 1 : 0) }
        try await say("open YouTube") { page?.host?.hasSuffix("youtube.com") == true }
        try await say("search for interstellar music") {
            page.map { PageLinks.isYouTubeResults($0, for: "interstellar music") } ?? false
        }
        try await say("play the third video") { onYouTube("/watch") }
        try await say("go back") { onYouTube("/results") }
        try await say("play the first video") { onYouTube("/watch") }
        try await say("scroll down a little") { agent.said.hasPrefix("Scrolled") }
        try await say("a little more") { agent.said.hasPrefix("Scrolled") }
        try await say("search Wikipedia for tide tables") { page?.host?.hasSuffix("wikipedia.org") == true }
        try await say("search DuckDuckGo for lighthouse history") { page?.host?.hasSuffix("duckduckgo.com") == true }
        try await say("open the first result") { page?.host.map { !$0.hasSuffix("duckduckgo.com") } ?? false }
        // Only when no tab of yours could be mistaken for it.
        if NaturalIntent.matchTab(query: "history of lighthouses", in: yours) == nil {
            try await say("open a new tab") { true }
            let count = await tabCount()
            try await say("close the history of lighthouses tab") { await tabCount() == count - 1 }
        }
        if calculator == nil {
            try await say("open Calculator") { calculator?.isActive == true }
            try await say("close Calculator") { calculator.map { AX.windowFrame(pid: $0.processIdentifier) == nil } ?? true }
            if calculator != nil { try await say("quit Calculator") { calculator == nil } }
        }
        try await say("open Safari, open YouTube, play Champions League final highlights") { onYouTube("/watch") }
    }

    /// Closes the tabs this check opened, and nothing else.
    @MainActor static func cleanUp() async {
        guard tabsBefore >= 0, agent != nil, agent.phase != .paused else {
            print("Left its tabs open, because someone was using the Mac.")
            return
        }
        for _ in 0..<8 {
            let now = await tabCount()
            guard now > max(1, tabsBefore) || (tabsBefore == 0 && now > 1) else { break }
            agent.send(text: "close tab")
            try? await Task.sleep(for: .milliseconds(700))
        }
        print("Tabs before: \(tabsBefore), after: \(await tabCount())")
    }

    @MainActor static func report() {
        guard !rows.isEmpty else { return }
        let times = rows.map(\.ms).sorted()
        print("\(rows.filter(\.ok).count) of \(rows.count) worked · median \(Int(times[times.count / 2])) ms · slowest \(Int(times.last!)) ms")
    }
}
