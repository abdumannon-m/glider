import Foundation

/// Pure Swift Model Context Protocol (MCP) JSON-RPC 2.0 codec for `Glider --mcp`.
/// Lets external coding agents (Claude Code, Codex, Cursor, Antigravity) safely observe and control macOS
/// through Glider's native Accessibility, Vision, Window Manager, and Safety gate — with zero Python.
public enum MCPProtocol {
    public static let protocolVersion = "2024-11-05"
    public static let serverName = "glider"
    public static let serverVersion = "1.0.0"

    public struct Request: Sendable {
        public let id: AnySendable?
        public let method: String
        public let params: [String: AnySendable]

        public init(id: AnySendable?, method: String, params: [String: AnySendable] = [:]) {
            self.id = id
            self.method = method
            self.params = params
        }
    }

    /// Minimal Sendable wrapper for JSON values crossing actor boundaries.
    public enum AnySendable: Equatable, Sendable {
        case null
        case bool(Bool)
        case int(Int)
        case double(Double)
        case string(String)
        case array([AnySendable])
        case object([String: AnySendable])

        public init(any: Any?) {
            guard let any else { self = .null; return }
            switch any {
            case is NSNull:
                self = .null
            case let n as NSNumber:
                // Check CFBoolean BEFORE Swift's `as Bool` bridge (which matches NSNumber(1)/NSNumber(0) as Bool!).
                if CFGetTypeID(n) == CFBooleanGetTypeID() {
                    self = .bool(n.boolValue)
                } else if floor(n.doubleValue) == n.doubleValue && abs(n.doubleValue) < Double(Int.max) {
                    self = .int(n.intValue)
                } else {
                    self = .double(n.doubleValue)
                }
            case let b as Bool:
                self = .bool(b)
            case let s as String:
                self = .string(s)
            case let arr as [Any]:
                self = .array(arr.map { AnySendable(any: $0) })
            case let dict as [String: Any]:
                self = .object(dict.mapValues { AnySendable(any: $0) })
            default:
                self = .string(String(describing: any))
            }
        }

        public var jsonObject: Any {
            switch self {
            case .null: return NSNull()
            case .bool(let b): return b
            case .int(let i): return i
            case .double(let d): return d
            case .string(let s): return s
            case .array(let a): return a.map(\.jsonObject)
            case .object(let d): return d.mapValues(\.jsonObject)
            }
        }

        public var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        public var boolValue: Bool? {
            if case .bool(let b) = self { return b }
            return nil
        }

        public var intValue: Int? {
            if case .int(let i) = self { return i }
            return nil
        }

        public var objectValue: [String: AnySendable]? {
            if case .object(let o) = self { return o }
            return nil
        }
    }

    public static func parseRequest(line: String) -> Request? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            let data = trimmed.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let method = obj["method"] as? String
        else { return nil }
        let id: AnySendable? = obj.keys.contains("id") ? AnySendable(any: obj["id"]) : nil
        let rawParams = obj["params"] as? [String: Any] ?? [:]
        let params = rawParams.mapValues { AnySendable(any: $0) }
        return Request(id: id, method: method, params: params)
    }

    public static func encodeResult(id: AnySendable?, result: [String: Any]) -> String {
        var payload: [String: Any] = [
            "jsonrpc": "2.0",
            "result": result,
        ]
        if let id { payload["id"] = id.jsonObject }
        return encodeLine(payload)
    }

    public static func encodeError(id: AnySendable?, code: Int, message: String) -> String {
        var payload: [String: Any] = [
            "jsonrpc": "2.0",
            "error": ["code": code, "message": message],
        ]
        if let id { payload["id"] = id.jsonObject }
        return encodeLine(payload)
    }

    public static func toolTextResult(_ text: String, isError: Bool = false) -> [String: Any] {
        var res: [String: Any] = [
            "content": [["type": "text", "text": text]]
        ]
        if isError { res["isError"] = true }
        return res
    }

    public static func initializeResult() -> [String: Any] {
        [
            "protocolVersion": protocolVersion,
            "capabilities": [
                "tools": [:]
            ],
            "serverInfo": [
                "name": serverName,
                "version": serverVersion,
            ],
        ]
    }

    public static func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "glider_status",
                "description": "Report Glider permissions (Accessibility, Screen Recording, Microphone), frontmost app, active AI provider, and display layout.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:],
                ],
            ],
            [
                "name": "glider_observe",
                "description": "Inspect the active macOS window and return ranked Accessibility UI elements (with IDs, roles, and screen coordinates), skipping password fields.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "query": [
                            "type": "string",
                            "description": "Optional goal/filter phrase to rank relevant elements first.",
                        ],
                        "include_page_text": [
                            "type": "boolean",
                            "description": "Include readable visible text from the active window.",
                        ],
                    ],
                ],
            ],
            [
                "name": "glider_read_page",
                "description": "Read visible readable text from the focused macOS window (articles, emails, docs, code) while skipping password fields.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "max_chars": ["type": "integer", "description": "Maximum characters to return (default 2400)."]
                    ],
                ],
            ],
            [
                "name": "glider_list_windows",
                "description": "List running foreground macOS apps and their primary window titles and screen frames.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:],
                ],
            ],
            [
                "name": "glider_act",
                "description": "Run a natural macOS command through Glider's fast local engine (open apps/URLs, split/tile windows, switch tabs, media keys, scroll, or click an Accessibility label). Defaults to dry_run=true for safety.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "command": [
                            "type": "string",
                            "description": "Natural command such as 'Split screen Safari and Notes', 'Open Terminal', or 'Scroll down'.",
                        ],
                        "dry_run": [
                            "type": "boolean",
                            "description": "Preview without executing (default true). Pass false to execute safe local actions.",
                        ],
                    ],
                    "required": ["command"],
                ],
            ],
            [
                "name": "glider_guide",
                "description": "Highlight a visible UI element on screen with a coaching circle and label without clicking it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "target": ["type": "string", "description": "Visible label of the UI element to point out."],
                        "label": ["type": "string", "description": "Short coaching callout text shown next to the highlight."],
                    ],
                    "required": ["target"],
                ],
            ],
        ]
    }

    private static func encodeLine(_ obj: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
            let s = String(data: data, encoding: .utf8)
        else { return "{}" }
        return s
    }
}
