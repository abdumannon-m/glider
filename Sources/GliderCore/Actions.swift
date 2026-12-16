import CoreFoundation
import Foundation

/// One thing the model asked Glider to do on screen. Coordinates are picture pixels.
public enum AgentAction: Equatable, Sendable {
    case click(x: Double, y: Double, button: MouseButton, count: Int)
    case move(x: Double, y: Double)
    case scroll(x: Double, y: Double, dx: Int, dy: Int)
    case typeText(String)
    case pressKeys(KeyCombo, label: String)
    case pointAt(x: Double, y: Double, label: String)
    case wait(seconds: Double)

    public enum MouseButton: String, Sendable { case left, right }

    /// Short words for the panel and the activity list.
    public var summary: String {
        switch self {
        case .click(let x, let y, let button, let count):
            return
                "\(count == 2 ? "Double-click" : button == .right ? "Right-click" : "Click") at \(Int(x)), \(Int(y))"
        case .move(let x, let y): return "Move to \(Int(x)), \(Int(y))"
        case .scroll(_, _, _, let dy): return dy < 0 ? "Scroll up" : "Scroll down"
        case .typeText(let text): return "Type “\(text.count > 40 ? String(text.prefix(40)) + "…" : text)”"
        case .pressKeys(_, let label): return "Press \(label)"
        case .pointAt(_, _, let label): return "Point at \(label)"
        case .wait(let seconds): return "Wait \(seconds)s"
        }
    }

    /// The picture point this action touches, if any.
    public var point: (Double, Double)? {
        switch self {
        case .click(let x, let y, _, _), .move(let x, let y), .scroll(let x, let y, _, _),
            .pointAt(let x, let y, _):
            return (x, y)
        default: return nil
        }
    }
}

/// A tool call from the model, turned into an action plus the model's own risk flag.
public struct ParsedCall: Equatable, Sendable {
    public init(action: AgentAction, modelSaysRisky: Bool, intent: String) {
        self.action = action
        self.modelSaysRisky = modelSaysRisky
        self.intent = intent
    }
    public var action: AgentAction
    /// The model says this sends, posts, deletes, buys or submits something.
    public var modelSaysRisky: Bool
    /// The model's one-line reason, shown when we ask the person to allow it.
    public var intent: String
}

public enum ToolError: Error, Equatable, CustomStringConvertible {
    case unknownTool(String)
    case badArguments(String)
    case outsideScreen

    public var description: String {
        switch self {
        case .unknownTool(let name): return "Unknown tool \(name)."
        case .badArguments(let why): return "Bad arguments: \(why)."
        case .outsideScreen: return "That point is outside the screen picture."
        }
    }
}

public enum Tools {
    /// Turn a tool call into an action, rejecting anything malformed or off-screen.
    public static func parse(name: String, argumentsJSON: String, mapping: ScreenMapping) throws -> ParsedCall {
        guard let data = argumentsJSON.data(using: .utf8),
            let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            throw ToolError.badArguments("arguments are not a JSON object")
        }
        func number(_ key: String) throws -> Double {
            if let n = args[key] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() {
                throw ToolError.badArguments("unexpected boolean")
            }
            if let v = args[key] as? Double, v.isFinite { return v }
            if let v = args[key] as? Int { return Double(v) }
            throw ToolError.badArguments("missing number \(key)")
        }
        func text(_ key: String) throws -> String {
            guard let v = args[key] as? String, !v.isEmpty else {
                throw ToolError.badArguments("missing text \(key)")
            }
            return v
        }
        func point() throws -> (Double, Double) {
            let x = try number("x")
            let y = try number("y")
            guard mapping.contains(imageX: x, imageY: y) else { throw ToolError.outsideScreen }
            return (x, y)
        }
        let risky = (args["needs_confirmation"] as? Bool) ?? false
        let intent = (args["intent"] as? String) ?? ""

        let action: AgentAction
        switch name {
        case "click":
            let (x, y) = try point()
            let button = AgentAction.MouseButton(rawValue: (args["button"] as? String) ?? "left") ?? .left
            let count = min(max((args["count"] as? Int) ?? 1, 1), 2)
            action = .click(x: x, y: y, button: button, count: count)
        case "move_pointer":
            let (x, y) = try point()
            action = .move(x: x, y: y)
        case "scroll":
            let (x, y) = try point()
            func delta(_ key: String) throws -> Int {
                if args[key] == nil { return 0 }
                return Int(max(-50, min(50, try number(key))).rounded())
            }
            let dy = try delta("dy")
            let dx = try delta("dx")
            guard dx != 0 || dy != 0 else { throw ToolError.badArguments("scroll needs dx or dy") }
            action = .scroll(x: x, y: y, dx: max(-50, min(50, dx)), dy: max(-50, min(50, dy)))
        case "type_text":
            let t = try text("text")
            guard t.count <= 2000 else { throw ToolError.badArguments("text longer than 2000 characters") }
            action = .typeText(t)
        case "press_keys":
            let label = try text("keys")
            do { action = .pressKeys(try KeyCombo.parse(label), label: label) } catch {
                throw ToolError.badArguments("unknown keys \(label)")
            }
        case "point_at":
            let (x, y) = try point()
            action = .pointAt(x: x, y: y, label: (args["label"] as? String) ?? "here")
        case "wait":
            action = .wait(seconds: max(0.1, min(5, (try? number("seconds")) ?? 1)))
        default:
            throw ToolError.unknownTool(name)
        }
        return ParsedCall(action: action, modelSaysRisky: risky, intent: intent)
    }

    /// Tool definitions sent to the model in the session settings.
    public static func definitions(imageWidth: Int, imageHeight: Int) -> [[String: Any]] {
        let xy: [String: Any] = [
            "x": [
                "type": "number",
                "description": "Pixels from the left of the latest screen picture (0-\(imageWidth - 1)).",
            ],
            "y": [
                "type": "number",
                "description": "Pixels from the top of the latest screen picture (0-\(imageHeight - 1)).",
            ],
        ]
        let common: [String: Any] = [
            "intent": ["type": "string", "description": "A few words on what this does, shown to the person."],
            "needs_confirmation": [
                "type": "boolean",
                "description": "true if this sends, posts, deletes, buys, submits or shares something.",
            ],
        ]
        func tool(_ name: String, _ description: String, _ props: [String: Any], _ required: [String])
            -> [String: Any]
        {
            [
                "type": "function", "name": name, "description": description,
                "parameters": [
                    "type": "object", "properties": props.merging(common) { a, _ in a }, "required": required,
                ],
            ]
        }
        return [
            tool(
                "click", "Click a point on screen.",
                xy.merging([
                    "button": ["type": "string", "enum": ["left", "right"]],
                    "count": ["type": "integer", "description": "1 or 2 (double-click)."],
                ]) { a, _ in a }, ["x", "y"]),
            tool(
                "move_pointer", "Move the pointer without clicking, e.g. to show a menu on hover.", xy,
                ["x", "y"]),
            tool(
                "scroll", "Scroll at a point. dy > 0 scrolls down, dy < 0 up; units are lines.",
                xy.merging([
                    "dx": ["type": "integer"], "dy": ["type": "integer"],
                ]) { a, _ in a }, ["x", "y"]),
            tool("type_text", "Type text into the focused field.", ["text": ["type": "string"]], ["text"]),
            tool(
                "press_keys", "Press a key or shortcut, e.g. \"return\", \"cmd+t\", \"cmd+shift+4\".",
                ["keys": ["type": "string"]], ["keys"]),
            tool(
                "point_at", "Draw a ring on screen to show the person where something is. Does not click.",
                xy.merging([
                    "label": ["type": "string"]
                ]) { a, _ in a }, ["x", "y", "label"]),
            tool("wait", "Wait for the screen to settle (0.1-5 seconds).", ["seconds": ["type": "number"]], []),
        ]
    }
}
