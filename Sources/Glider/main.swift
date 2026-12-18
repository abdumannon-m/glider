import AppKit
import GliderCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agent = Agent()
    private var panel: PanelController!
    private let watcher = InputWatcher()
    private var hotkey: Hotkey?
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = PanelController(agent: agent)
        panel.show()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
            let icon = NSImage(contentsOf: url)
        {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = true
            statusItem.button?.image = icon
            statusItem.button?.toolTip = "Glider"
        } else {
            statusItem.button?.image = NSImage(
                systemSymbolName: "paperplane.fill", accessibilityDescription: "Glider")
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Show or hide Glider", action: #selector(togglePanel), keyEquivalent: "")
        menu.addItem(withTitle: "Start or stop", action: #selector(toggleAgent), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Send Feedback…", action: #selector(openFeedback), keyEquivalent: "")
        menu.addItem(withTitle: "Glider on GitHub", action: #selector(openGitHub), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Glider", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { $0.target = $0.action == #selector(NSApplication.terminate(_:)) ? nil : self }
        statusItem.menu = menu

        watcher.onEscTwice = { [weak self] in self?.agent.stop(reason: "Stopped with Esc.") }
        watcher.onPersonInput = { [weak self] moveOnly in self?.agent.personTookOver(moveOnly: moveOnly) }
        watcher.start()

        hotkey = Hotkey { [weak self] in
            guard let self else { return }
            self.panel.show()
            self.agent.toggle()
        }

        // `--demo`: play the pointer demo right after launch (no key, no clicks), handy for checking the overlay.
        if CommandLine.arguments.contains("--demo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.agent.runDemo() }
        }

        // Local session recording is opt-in (off by default for privacy).
        // Enable in Settings → Advanced, via `--record-session [dir]`, or by setting `GLIDER_RECORD_DIR`.
        var recordDir: URL?
        let hasRecordFlag = CommandLine.arguments.contains("--record-session")
        if let idx = CommandLine.arguments.firstIndex(of: "--record-session") {
            let next = idx + 1 < CommandLine.arguments.count ? CommandLine.arguments[idx + 1] : nil
            if let next, !next.hasPrefix("-") {
                recordDir = URL(fileURLWithPath: next, isDirectory: true)
            }
        }
        let hasEnvRecordDir = !(ProcessInfo.processInfo.environment["GLIDER_RECORD_DIR"] ?? "").isEmpty
        if hasRecordFlag || hasEnvRecordDir || agent.sessionRecordingEnabled {
            agent.startRecording(directory: recordDir)
        }
    }

    func applicationWillTerminate(_ note: Notification) {
        agent.stopRecording()
    }

    @objc private func togglePanel() { panel.toggleVisible() }
    @objc private func toggleAgent() {
        panel.show()
        agent.toggle()
    }
    @objc private func openFeedback() {
        if let url = URL(string: "https://abdumannon-m.github.io/glider/feedback.html") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/abdumannon-m/glider") {
            NSWorkspace.shared.open(url)
        }
    }
}

// `Glider --selftest <result-file>`: click the fixture window's button through the same
// path the model uses (picture pixels -> screen points -> mouse events) and report whether it landed.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--selftest" {
    Task { @MainActor in exit(await SelfTest.run(resultFile: CommandLine.arguments[2])) }
    dispatchMain()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
