import Foundation

/// Controls how Glider interacts with your Mac.
public enum ExecutionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case drive = "Drive"
    case background = "Background"
    case dryRun = "Dry-run"
    case guide = "Guide"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .drive: return "Drive"
        case .background: return "Bg"
        case .dryRun: return "Dry"
        case .guide: return "Guide"
        }
    }

    public var summary: String {
        switch self {
        case .drive:
            return "Full control with mouse & keyboard. Moving your pointer or typing pauses Glider; Esc twice stops."
        case .background:
            return "Acts inside apps via Accessibility whenever possible so your mouse cursor stays put while you keep working."
        case .dryRun:
            return "Previews every planned click, key, or window action visually on screen without executing anything."
        case .guide:
            return "Answers “how do I…?” with visual circles, boxes, arrows, and coaching steps — never clicks or types."
        }
    }

    /// True when the mode must NEVER mutate macOS state or post physical mouse/keyboard input.
    public var isReadOnly: Bool {
        self == .dryRun || self == .guide
    }

    /// Detects visual coaching questions like "how do I export a PDF?" or "where is the share button?".
    public static func looksLikeGuideQuestion(_ raw: String) -> Bool {
        let low = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !low.isEmpty else { return false }
        let prefixes = [
            "how do i ", "how can i ", "how to ", "where is ", "where's ", "where are ",
            "show me where ", "show me how ", "point me to ", "guide me ", "walk me through ",
            "как мне ", "где находится ", "покажи где ", "покажи как ",
        ]
        return prefixes.contains(where: { low.hasPrefix($0) })
    }
}

/// Visual coaching overlays rendered in Guide mode (never clicks or types).
public enum GuideStyle: String, Codable, Sendable {
    case circle
    case box
    case arrow
}

public struct GuideCallout: Equatable, Sendable {
    public let elementID: Int
    public let style: GuideStyle
    public let label: String

    public init(elementID: Int, style: GuideStyle, label: String) {
        self.elementID = elementID
        self.style = style
        self.label = label
    }

    public static func parse(argumentsJSON: String) -> GuideCallout? {
        guard let data = argumentsJSON.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let id = obj["id"] as? Int
        else { return nil }
        let styleRaw = (obj["style"] as? String ?? "circle").lowercased()
        let style = GuideStyle(rawValue: styleRaw) ?? .circle
        let label = (obj["label"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return GuideCallout(elementID: id, style: style, label: label.isEmpty ? "Look here" : label)
    }
}
