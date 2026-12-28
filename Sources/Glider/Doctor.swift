import AppKit
import Foundation
import GliderCore

/// Diagnostics & readiness reporting (`Glider --doctor [--json] [--ping]` + `readiness.json`).
/// Never writes API keys or user text.
enum Doctor {
    struct Report: Encodable {
        let version: String
        let macosVersion: String
        let architecture: String
        let permissions: [String: Bool]
        let displays: Int
        let engine: String
        let executionMode: String
        let provider: String
        let model: String
        let keyAvailable: Bool
        let hotkey: String
        let pushToTalk: Bool
        let sessionRecording: Bool
        let problems: [String]
    }

    static func readinessURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Glider", isDirectory: true).appendingPathComponent("readiness.json")
    }

    @MainActor
    static func snapshot() -> Report {
        let perms = Permissions.current()
        let provider = AIProvider(rawValue: UserDefaults.standard.string(forKey: "aiProvider") ?? "") ?? .openai
        let engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .budget
        let execMode = ExecutionMode(rawValue: UserDefaults.standard.string(forKey: "executionMode") ?? "") ?? .drive
        let customModel = UserDefaults.standard.string(forKey: "customModel") ?? ""
        let model = customModel.isEmpty ? provider.defaultModel : customModel
        let keyPresent = !provider.requiresAPIKey || KeyStore.hasKey(for: provider)
        let hotkey: HotkeyConfig = {
            if let data = UserDefaults.standard.data(forKey: "hotkeyConfig"),
                let cfg = try? JSONDecoder().decode(HotkeyConfig.self, from: data), cfg.isValid
            {
                return cfg
            }
            return .defaultToggle
        }()

        var problems: [String] = []
        if !perms.control {
            problems.append("Accessibility permission is off — enable Glider in System Settings → Privacy & Security → Accessibility.")
        }
        if !perms.screen {
            problems.append("Screen Recording permission is off — enable Glider in System Settings → Privacy & Security → Screen & System Audio Recording, then Quit & Reopen.")
        }
        if !perms.mic {
            problems.append("Microphone permission is off — enable Glider in System Settings → Privacy & Security → Microphone.")
        }
        if engine != .local && provider.requiresAPIKey && !keyPresent {
            problems.append("No API key saved for \(provider.displayName) (local commands still work free; add a key in Settings or switch to Local / Ollama).")
        }

        var arch = "unknown"
        #if arch(arm64)
            arch = "arm64 (Apple Silicon)"
        #elseif arch(x86_64)
            arch = "x86_64 (Intel)"
        #endif

        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? MCPProtocol.serverVersion
        return Report(
            version: version,
            macosVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: arch,
            permissions: [
                "accessibility": perms.control,
                "screen_recording": perms.screen,
                "microphone": perms.mic,
            ],
            displays: Int(displayCount),
            engine: engine == .budget ? "Smart" : engine.rawValue,
            executionMode: execMode.rawValue,
            provider: provider.rawValue,
            model: model,
            keyAvailable: keyPresent,
            hotkey: hotkey.displayString,
            pushToTalk: hotkey.isPushToTalk,
            sessionRecording: UserDefaults.standard.bool(forKey: "sessionRecordingEnabled"),
            problems: problems)
    }

    @MainActor
    static func writeReadinessFile() {
        let report = snapshot()
        let url = readinessURL()
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(report)
            try data.write(to: url, options: .atomic)
        } catch {}
    }

    @MainActor
    static func runCLI(args: [String]) async -> Int32 {
        let asJSON = args.contains("--json")
        let shouldPing = args.contains("--ping")
        let report = snapshot()

        var pingResult: (ok: Bool, detail: String, latencyMs: Int)?
        if shouldPing {
            let provider = AIProvider(rawValue: report.provider) ?? .openai
            let cfg = RouterConfig(
                provider: provider,
                apiKey: KeyStore.load(for: provider) ?? "",
                model: UserDefaults.standard.string(forKey: "customModel") ?? "",
                detailModel: UserDefaults.standard.string(forKey: "customDetailModel") ?? "",
                baseURL: UserDefaults.standard.string(forKey: "customBaseURL") ?? "")
            pingResult = await Router.ping(config: cfg)
        }

        if asJSON {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(report), let s = String(data: data, encoding: .utf8) {
                print(s)
            }
            return report.problems.isEmpty ? 0 : 1
        }

        print("Glider \(report.version) Doctor")
        print("──────────────────────────────")
        print("System:       \(report.macosVersion) · \(report.architecture)")
        print("Displays:     \(report.displays)")
        print("Permissions:")
        print("  Accessibility:    \(report.permissions["accessibility"] == true ? "OK" : "MISSING")")
        print("  Screen Recording: \(report.permissions["screen_recording"] == true ? "OK" : "MISSING")")
        print("  Microphone:       \(report.permissions["microphone"] == true ? "OK" : "MISSING")")
        print("Configuration:")
        print("  Engine / Mode:    \(report.engine) · \(report.executionMode)")
        print("  AI Provider:      \(report.provider) (\(report.model)) · key=\(report.keyAvailable ? "ready" : "not set")")
        print("  Shortcut:         \(report.hotkey) (\(report.pushToTalk ? "Push-to-talk" : "Toggle"))")
        print("  Session Logging:  \(report.sessionRecording ? "enabled (local)" : "off (default)")")

        if let pingResult {
            print("Provider Ping: \(pingResult.ok ? "OK" : "FAILED") — \(pingResult.detail)")
        }

        if report.problems.isEmpty {
            print("\nAll checks passed! Glider is ready.")
            return 0
        } else {
            print("\nItems to fix:")
            for (i, p) in report.problems.enumerated() {
                print("  \(i + 1). \(p)")
            }
            return 0
        }
    }
}
