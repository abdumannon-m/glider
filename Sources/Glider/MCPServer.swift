import AppKit
import Foundation
import GliderCore

/// Pure-Swift stdio Model Context Protocol (MCP) server (`Glider --mcp`).
/// Allows coding agents (Claude Code, Codex, Cursor, Antigravity) to observe macOS UI and
/// invoke safe local Glider actions over JSON-RPC 2.0 stdio with zero Python runtime.
enum MCPServer {
    static func runStdio() async -> Int32 {
        let stdin = FileHandle.standardInput
        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while true {
            let chunk = stdin.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let nlIdx = buffer.firstIndex(of: newline) {
                let lineData = buffer[..<nlIdx]
                buffer.removeSubrange(...nlIdx)
                guard let line = String(data: lineData, encoding: .utf8) else { continue }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }
                if let response = await handleLine(trimmed) {
                    writeLine(response)
                }
            }
        }
        return 0
    }

    private static func writeLine(_ s: String) {
        if let data = (s + "\n").data(using: .utf8) {
            FileHandle.standardOutput.write(data)
        }
    }

    @MainActor
    private static func handleLine(_ line: String) async -> String? {
        guard let req = MCPProtocol.parseRequest(line: line) else {
            return MCPProtocol.encodeError(id: nil, code: -32700, message: "Invalid JSON-RPC request")
        }

        // JSON-RPC notifications have no id and expect no response.
        if req.method.hasPrefix("notifications/") {
            return nil
        }

        switch req.method {
        case "initialize":
            return MCPProtocol.encodeResult(id: req.id, result: MCPProtocol.initializeResult())
        case "ping":
            return MCPProtocol.encodeResult(id: req.id, result: [:])
        case "tools/list":
            return MCPProtocol.encodeResult(id: req.id, result: ["tools": MCPProtocol.toolDefinitions()])
        case "tools/call":
            let toolName = req.params["name"]?.stringValue ?? ""
            let args = req.params["arguments"]?.objectValue ?? [:]
            let result = await dispatchTool(name: toolName, args: args)
            return MCPProtocol.encodeResult(id: req.id, result: result)
        default:
            return MCPProtocol.encodeError(id: req.id, code: -32601, message: "Method not found: \(req.method)")
        }
    }

    @MainActor
    private static func dispatchTool(name: String, args: [String: MCPProtocol.AnySendable]) async -> [String: Any] {
        switch name {
        case "glider_status":
            let report = Doctor.snapshot()
            let front = NSWorkspace.shared.frontmostApplication
            let summary: [String: Any] = [
                "version": report.version,
                "architecture": report.architecture,
                "permissions": report.permissions,
                "displays": report.displays,
                "provider": report.provider,
                "model": report.model,
                "execution_mode": report.executionMode,
                "frontmost_app": front?.localizedName ?? "Unknown",
                "frontmost_bundle": front?.bundleIdentifier ?? "",
                "problems": report.problems,
            ]
            return MCPProtocol.toolTextResult(ProviderCodec.encodeJSON(summary))

        case "glider_read_page":
            guard InputExecutor.hasPermission else {
                return MCPProtocol.toolTextResult("Accessibility permission is required to read window text.", isError: true)
            }
            guard let front = NSWorkspace.shared.frontmostApplication else {
                return MCPProtocol.toolTextResult("No frontmost application.", isError: true)
            }
            let maxChars = min(8000, max(200, args["max_chars"]?.intValue ?? 2400))
            let text = AX.visiblePageText(pid: front.processIdentifier, maxChars: maxChars)
            let header = "App: \(front.localizedName ?? "Unknown") (\(front.bundleIdentifier ?? ""))\n\n"
            return MCPProtocol.toolTextResult(header + (text.isEmpty ? "(No readable text exposed via Accessibility.)" : text))

        case "glider_list_windows":
            let apps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && !$0.isTerminated
            }
            var lines: [String] = []
            for app in apps {
                let name = app.localizedName ?? "App"
                let bundle = app.bundleIdentifier ?? ""
                let title = InputExecutor.hasPermission ? (AX.windowTitle(pid: app.processIdentifier) ?? "") : ""
                let frame = InputExecutor.hasPermission ? AX.windowFrame(pid: app.processIdentifier) : nil
                let rectDesc = frame.map { "(\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height)))" } ?? "no-window"
                let frontTag = app.isActive ? " [FRONT]" : ""
                lines.append("- \(name) [\(bundle)]\(frontTag) \(rectDesc)\(title.isEmpty ? "" : " · \(title)")")
            }
            return MCPProtocol.toolTextResult(lines.isEmpty ? "No foreground apps found." : lines.joined(separator: "\n"))

        case "glider_observe":
            guard InputExecutor.hasPermission else {
                return MCPProtocol.toolTextResult("Accessibility permission is required to observe UI elements.", isError: true)
            }
            guard let focus = Focus() else {
                return MCPProtocol.toolTextResult("No focused window available.", isError: true)
            }
            let index = WindowIndex()
            let controls = (try? await index.read(focus, force: true)) ?? ControlIndex()
            let elements = ScreenMap.build(ax: controls.items, ocr: [])
            let query = args["query"]?.stringValue ?? ""
            let ranked = query.isEmpty
                ? Array(elements.prefix(48))
                : ScreenMap.shortlist(elements, command: query, bounds: focus.bounds, focusBounds: focus.bounds)
            var out = "App: \(focus.bundle) · Window: \(focus.bounds.map { "\(Int($0.width))x\(Int($0.height))" } ?? "unknown")\n"
            out += "Elements (\(ranked.count)):\n"
            out += ScreenMap.serialize(ranked)
            if args["include_page_text"]?.boolValue == true {
                let text = AX.visiblePageText(pid: focus.pid, maxChars: 2400)
                if !text.isEmpty {
                    out += "\n\nReadable text:\n\(text)"
                }
            }
            return MCPProtocol.toolTextResult(out)

        case "glider_act":
            let command = (args["command"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !command.isEmpty else {
                return MCPProtocol.toolTextResult("Missing required parameter: command", isError: true)
            }
            let dryRun = args["dry_run"]?.boolValue ?? true
            if let intent = NaturalIntent(command) {
                if dryRun {
                    return MCPProtocol.toolTextResult("DRY RUN — resolved local NaturalIntent: \(intent). Pass dry_run=false to execute.")
                }
                let result = executeLocalNaturalIntent(intent)
                return MCPProtocol.toolTextResult(result)
            }
            if let shortcut = Shortcut(command), let url = shortcut.url {
                if dryRun {
                    return MCPProtocol.toolTextResult("DRY RUN — would open URL: \(url.absoluteString). Pass dry_run=false to execute.")
                }
                NSWorkspace.shared.open(url)
                return MCPProtocol.toolTextResult("Opened \(url.absoluteString).")
            }
            return MCPProtocol.toolTextResult(
                "Command '\(command)' did not match a local fast-path intent. Try an app launch, URL, scroll, media key, or window split command, or observe elements with glider_observe.",
                isError: true)

        case "glider_guide":
            let target = (args["target"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else {
                return MCPProtocol.toolTextResult("Missing required parameter: target", isError: true)
            }
            guard InputExecutor.hasPermission, let focus = Focus() else {
                return MCPProtocol.toolTextResult("Accessibility permission and a focused window are required.", isError: true)
            }
            let index = WindowIndex()
            let controls = (try? await index.read(focus, force: true)) ?? ControlIndex()
            let elements = ScreenMap.build(ax: controls.items, ocr: [])
            guard let hit = ScreenMap.matchLocal(command: "click \(target)", in: elements) else {
                return MCPProtocol.toolTextResult("Could not find visible Accessibility element matching '\(target)'.", isError: true)
            }
            let label = args["label"]?.stringValue ?? hit.label
            return MCPProtocol.toolTextResult(
                "Located '\(hit.label)' (\(hit.role)) at screen point (\(Int(hit.rect.midX)), \(Int(hit.rect.midY))), size \(Int(hit.rect.width))x\(Int(hit.rect.height)). Callout: \(label)")

        default:
            return MCPProtocol.toolTextResult("Unknown tool: \(name)", isError: true)
        }
    }

    @MainActor
    private static func executeLocalNaturalIntent(_ intent: NaturalIntent) -> String {
        switch intent {
        case .openApp(let name, _):
            if let running = NSWorkspace.shared.runningApplications.first(where: {
                ($0.localizedName ?? "").caseInsensitiveCompare(name) == .orderedSame
            }) {
                running.activate()
                return "Activated \(name)."
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
                return "Launched \(name)."
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            proc.arguments = ["-a", name]
            try? proc.run()
            return "Requested launch of \(name)."
        case .openURL(let url, let label, _):
            NSWorkspace.shared.open(url)
            return "Opened \(label) (\(url.absoluteString))."
        case .media(let key):
            InputExecutor().pressMediaKey(key)
            return "Sent media key: \(key.rawValue)."
        case .scroll(let dy):
            guard InputExecutor.hasPermission else { return "Accessibility permission required to scroll." }
            let loc = CGEvent(source: nil)?.location ?? CGPoint(x: 600, y: 400)
            InputExecutor().scroll(at: loc, dx: 0, dy: dy)
            return "Scrolled dy=\(dy)."
        case .search(let query, let site):
            // No page is in front of an MCP client, so an unnamed site means the web.
            guard let site = site ?? SearchSite.named("google"), let url = site.url(for: query) else {
                return "Couldn’t build a search for \(query)."
            }
            NSWorkspace.shared.open(url)
            return "Searched \(site.label) for \(query)."
        case .greeting:
            return "Glider MCP server is ready."
        default:
            return "Intent \(intent) is best executed through the interactive Glider app."
        }
    }
}
