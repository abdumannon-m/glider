import Foundation

/// Decides which actions must wait for the person's "Allow".
///
/// The model flags its own risky steps, but a model can be wrong or tricked by text on screen,
/// so a local rule also catches the usual "send" moves in apps where they reach other people.
public struct SafetyPolicy: Sendable {
    /// Apps where pressing Return or clicking can send a message or a file to someone.
    public var sendingApps: Set<String> = [
        "com.apple.MobileSMS", "com.apple.mail", "com.tinyspeck.slackmacgap", "ru.keepcoder.Telegram",
        "com.hnc.Discord", "net.whatsapp.WhatsApp", "com.microsoft.teams2", "com.microsoft.Outlook",
        "us.zoom.xos",
    ]

    public init() {}

    public enum Verdict: Equatable, Sendable {
        case allow
        case ask(reason: String)
    }

    public func check(_ call: ParsedCall, frontmostBundleID: String?, target: String? = nil) -> Verdict {
        if call.action.isVisualOnly { return .allow }
        let label = target ?? ""
        let effect = Request.normalize(label + " " + call.intent)
        let terms = Set(effect.split(separator: " ").map(String.init))
        let risky: Set<String> = [
            "send", "post", "delete", "remove", "trash", "discard", "buy", "purchase", "pay", "share", "submit",
            "publish", "erase", "reset", "transfer", "order", "download", "password", "clear", "install",
            "authorize", "allow", "approve", "confirm", "subscribe", "grant", "invite", "upload", "save",
            "checkout", "quit", "close",
        ]
        if !terms.isDisjoint(with: risky) || effect.contains("sign out") || effect.contains("log out") {
            return .ask(reason: label.isEmpty ? call.intent : label)
        }
        if call.modelSaysRisky {
            return .ask(reason: call.intent.isEmpty ? call.action.summary : call.intent)
        }
        let inSendingApp = frontmostBundleID.map(sendingApps.contains) ?? false
        switch call.action {
        case .click:
            if label.isEmpty || inSendingApp {
                return .ask(reason: label.isEmpty ? "Click an unidentified control" : label)
            }
        case .pressKeys(let combo, _):
            if combo.isReturn && inSendingApp {
                return .ask(reason: "Press Return in a messaging app (this may send)")
            }
            if combo.isDelete && combo.command {
                return .ask(reason: "Delete with Command (this may remove files)")
            }
            if combo.command || combo.control || combo.isReturn && frontmostBundleID != "com.apple.TextEdit" {
                return .ask(reason: call.action.summary)
            }
        case .typeText(let text):
            if text.contains(where: { $0.isNewline }) {
                return .ask(reason: "Type text ending a line in a messaging app (this may send)")
            }
        default:
            break
        }
        return .allow
    }
}

/// Spots Esc pressed twice within a short window: the emergency stop.
public struct DoublePressDetector: Sendable {
    public var window: TimeInterval
    private var last: TimeInterval?

    public init(window: TimeInterval = 1.0) { self.window = window }

    /// Feed each Esc press time; returns true on the second press inside the window.
    public mutating func press(at time: TimeInterval) -> Bool {
        if let last, time - last <= window {
            self.last = nil
            return true
        }
        last = time
        return false
    }
}

/// Decides whether a new screen picture is worth sending: only when it changed, and not too often.
public struct FrameGate: Sendable {
    public var minInterval: TimeInterval
    private var lastSent: TimeInterval?
    private var lastSignature: [UInt8] = []

    public init(minInterval: TimeInterval = 1.5) { self.minInterval = minInterval }

    /// `signature` is a tiny grey thumbnail of the frame (for example 16 x 10 pixels).
    public mutating func shouldSend(signature: [UInt8], at time: TimeInterval, force: Bool = false) -> Bool {
        if !force, let lastSent, time - lastSent < minInterval { return false }
        if !force && !lastSignature.isEmpty && !FrameGate.differs(lastSignature, signature) { return false }
        lastSent = time
        lastSignature = signature
        return true
    }

    /// True when enough thumbnail pixels moved by a visible amount.
    public static func differs(_ a: [UInt8], _ b: [UInt8], pixelThreshold: Int = 12, fraction: Double = 0.01)
        -> Bool
    {
        guard a.count == b.count, !a.isEmpty else { return true }
        var changed = 0
        for i in 0..<a.count where abs(Int(a[i]) - Int(b[i])) > pixelThreshold { changed += 1 }
        return Double(changed) / Double(a.count) >= fraction
    }
}

extension AgentAction {
    var isVisualOnly: Bool {
        switch self {
        case .pointAt, .wait: return true
        default: return false
        }
    }
}
