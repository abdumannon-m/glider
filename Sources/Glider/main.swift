import AppKit
import GliderCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agent = Agent()
    private var panel: PanelController!
    private let onboarding = OnboardingController()
    private let watcher = InputWatcher()
    private var hotkey: Hotkey?
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = PanelController(agent: agent)
        panel.uiState.onOpenOnboarding = { [weak self] in self?.openOnboarding() }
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
        menu.addItem(withTitle: "Type a command…", action: #selector(openTypeCommand), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Welcome & Setup…", action: #selector(openOnboarding), keyEquivalent: "")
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

        hotkey = Hotkey(
            config: agent.hotkeyConfig,
            onPress: { [weak self] in
                guard let self else { return }
                self.panel.show()
                self.agent.handleHotkeyPress()
            },
            onRelease: { [weak self] in
                self?.agent.handleHotkeyRelease()
            }
        )
        agent.onHotkeyConfigChange = { [weak self] next in
            self?.hotkey?.update(next)
        }

        // Write privacy-safe readiness.json (permissions & active config only; never keys or user text).
        Doctor.writeReadinessFile()

        // `--demo`: play the pointer demo right after launch (no key, no clicks), handy for checking the overlay.
        if CommandLine.arguments.contains("--demo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.agent.runDemo() }
        } else if !UserDefaults.standard.bool(forKey: "completedOnboardingV1")
            && !CommandLine.arguments.contains("--no-onboarding")
        {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.openOnboarding()
            }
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
    @objc private func openTypeCommand() {
        panel.show()
        panel.uiState.typingOpen = true
    }
    @objc private func openOnboarding() {
        onboarding.show(agent: agent) { [weak self] in
            Doctor.writeReadinessFile()
            self?.panel.show()
        }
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

// Headless CLI utilities: `--version`, `--help`, `--doctor`, `--mcp`, `--selftest`.
if CommandLine.arguments.contains("--version") {
    let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? MCPProtocol.serverVersion
    print("Glider \(ver)")
    exit(0)
}

if CommandLine.arguments.contains("--help") || CommandLine.arguments.contains("-h") {
    print("""
    Glider — Open-source, voice-first macOS assistant (MIT License)

    Usage:
      Glider                          Launch the macOS floating voice assistant
      Glider --doctor [--json|--ping] Check permissions, displays, and AI provider readiness
      Glider --mcp                    Run the native Swift MCP server over JSON-RPC stdio
      Glider --demo                   Play the zero-permission pointer demo on launch
      Glider --record-session [dir]   Opt-in local session recording for debugging/benchmarks
      Glider --no-onboarding          Skip the first-launch welcome wizard
      Glider --version                Print version information
    """)
    exit(0)
}

if CommandLine.arguments.contains("--doctor") {
    Task { @MainActor in
        let code = await Doctor.runCLI(args: Array(CommandLine.arguments.dropFirst()))
        exit(code)
    }
    dispatchMain()
}

if CommandLine.arguments.contains("--mcp") {
    Task {
        let code = await MCPServer.runStdio()
        exit(code)
    }
    dispatchMain()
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
