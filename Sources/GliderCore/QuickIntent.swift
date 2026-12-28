import Foundation

/// Only these read-only predictions may be retained across transcript updates.
public struct QuickIntent: Equatable, Sendable {
    public let request:Request
    public var visual:Bool {request.role != .toggle && request.role != .field}
    public init?(_ raw:String) {
        guard (3...240).contains(raw.count),NaturalIntent(raw) == nil,DirectIntent(raw) == nil,Shortcut(raw) == nil,Planner.chain(raw) == nil,
              Planner.field(raw) == nil,let req = Request(Planner.canonical(raw)) else {return nil}
        request = req
    }
    public static func ==(a:Self,b:Self)->Bool {
        a.request.query == b.request.query && a.request.verb == b.request.verb && a.request.role == b.request.role
    }
}

/// Time since the most recent voiced audio sample, independent of partial transcript timing.
public struct SpeechEndpoint:Sendable {
    public static let contextStrings = [
            "Hey Glider", "Glider", "Antigravity", "Gemini", "Claude", "Claude code", "OpenAI", "ChatGPT",
            "Chrome", "Safari", "Telegram", "YouTube", "YouTube tab", "Safari tab", "Finder", "Gmail", "Sheets",
            "Notion", "Slack", "VS Code", "Terminal", "Settings", "Compose", "Subject", "email", "poem",
            "chat", "folder", "sidebar", "tab", "new tab", "in this tab", "checkbox", "Name Box", "switch to tab",
            "split view", "split screen", "half screen", "side by side", "snap left", "snap right",
            "left half", "right half", "maximize", "center window", "swap sides",
            "type hello", "Saved Messages", "Cobalt",
            "play the first video", "search YouTube for", "search Google for", "Wikipedia", "WhatsApp", "full screen",
            "scroll down", "close tab", "Spotify", "GitHub", "Reddit",
        ]

    public private(set) var voiced = 0.0
    public private(set) var quiet = 0.0
    public private(set) var ended = false
    public private(set) var speechPeak = 0.0
    public private(set) var noiseFloor = 0.0
    public let quietThreshold: Double
    public init(quietThreshold: Double = 0.60) { self.quietThreshold = quietThreshold }
    public mutating func observe(power:Double,duration:Double,hasWords:Bool,incomplete:Bool = false)->Bool {
        guard !ended, power.isFinite, duration > 0, duration <= 0.5 else {return false}
        // Adaptive voiced threshold: handles ambient room/fan/AC hum (e.g. 0.00015–0.0005)
        // while staying sensitive to quiet speech in silent rooms (minimum floor 0.00008).
        let peakBased = min(speechPeak * 0.045, 0.0025)
        let floorBased = noiseFloor > 0 ? min(noiseFloor * 2.8, speechPeak > 0 ? speechPeak * 0.35 : 0.002) : 0.0
        let threshold = max(0.00008, peakBased, floorBased)

        if power > threshold {
            voiced += duration
            quiet = 0
            if power > speechPeak { speechPeak = power }
            else { speechPeak = speechPeak * 0.995 + power * 0.005 }
        } else {
            if noiseFloor == 0 || power < noiseFloor {
                noiseFloor = power
            } else {
                noiseFloor = noiseFloor * 0.92 + power * 0.08
            }
            if voiced > 0 { quiet += duration }
        }
        let needed = incomplete ? max(quietThreshold, 1.45) : quietThreshold
        guard hasWords, voiced >= 0.14, quiet >= needed else {return false}
        ended = true
        return true
    }

    /// A pause long enough to start a command that is already complete, while the microphone keeps listening.
    public static func isShortPause(quiet: Double, sinceTextChanged: Double) -> Bool {
        quiet >= 0.22 && sinceTextChanged >= 0.20
    }

    /// True when the spoken phrase clearly trails off mid-sentence (e.g. "and then type in", "search for").
    public static func isIncomplete(_ text: String) -> Bool {
        let words = text.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!,;:"))
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard let last = words.last else { return false }
        let trailingWords: Set<String> = [
            "and", "then", "or", "but", "so", "because",
            "type", "write", "say", "enter", "search", "find", "open", "click", "press", "select", "switch", "go",
            "in", "into", "to", "for", "of", "on", "at", "with", "from", "about", "by",
            "the", "a", "an", "my", "can", "could", "would", "called", "named", "saying", "titled",
        ]
        if ["no", "actually", "instead", "sorry"].contains(last) { return true }
        if ["turn off", "switch off", "turn on", "switch on", "enable", "disable"].contains(words.suffix(2).joined(separator: " "))
            || last == "enable" || last == "disable" { return true }
        if trailingWords.contains(last) { return true }
        if words.count >= 2 {
            let tail2 = words[words.count - 2] + " " + last
            if ["type in", "go to", "switch to", "click on", "search for", "look for", "and then",
                "can you", "could you", "would you", "will you"].contains(tail2) {
                return true
            }
        }
        return false
    }
}

public enum VisionTier: String, CaseIterable, Sendable {
    case budget = "gpt-6-luna"
    case detail = "gpt-6.1-terra"
    public func needsDetail(reply:String, callCount:Int) -> Bool {
        self == .budget && callCount == 0 &&
        reply.trimmingCharacters(in:.whitespacesAndNewlines) == "NEED_VISUAL_DETAIL"
    }
}

public enum DirectIntent:Equatable,Sendable {
    case running(String), browserTab(String), reveal(Int), mailSearch(String), find(String)
    case invalid
    public init?(_ input:String) {
        let raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        let lower = raw.lowercased()
        let bare = lower.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
        let routes = ["switch to app ", "switch to tab ", "switch to browser tab ", "reveal result ", "search mail for ", "find in page "]
        guard let prefix = routes.first(where:{lower.hasPrefix($0) || bare == String($0.dropLast())}) else {return nil}
        var value = String(raw.dropFirst(min(raw.count, prefix.count))).trimmingCharacters(in:.whitespaces)
        switch prefix {
        case "switch to app ", "reveal result ":
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
        case "switch to tab ", "switch to browser tab ":
            if value.hasSuffix("."), !value.hasSuffix("..") { value.removeLast() }
            value = value.trimmingCharacters(in: .whitespaces)
        default: break
        }
        guard !value.isEmpty, value.count <= 180,!value.contains(where:\.isNewline),
              !value.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl}),
              !lower.contains(" then ") else { self = .invalid;return }
        switch prefix {
        case "switch to app ":self = .running(value)
        case "switch to tab ", "switch to browser tab ":self = .browserTab(value)
        case "search mail for ":self = .mailSearch(value)
        case "find in page ":self = .find(value)
        default:
            guard let n = Int(value),(1...30).contains(n) else {self = .invalid;return}
            self = .reveal(n)
        }
    }
    public static func exact(_ value:String, in labels:[String])->Int? {
        let matches = labels.indices.filter{labels[$0].caseInsensitiveCompare(value) == .orderedSame}
        return matches.count == 1 ? matches.first : nil
    }
}
