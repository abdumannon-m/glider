import Foundation

/// Instant actions the AI model may call by name, so one reply can do what used to take several rounds.
public enum ModelTools {
    public static let browserActions = [
        "new_tab", "close_tab", "reopen_tab", "next_tab", "previous_tab", "switch_tab", "back", "forward", "reload",
        "address_bar",
    ]
    public static let mediaActions = ["play_pause", "next_track", "previous_track", "volume_up", "volume_down", "mute"]

    /// Tools that never look at the numbered screen list, so they work after the screen has changed.
    private static let screenFree: Set<String> = [
        "open_app", "open_url", "arrange_windows", "web_search", "play_video", "browser", "media", "answer_user", "read_page",
        "scroll",
    ]

    /// Turns a tool call into a local action. Unknown or incomplete calls give nil.
    public static func intent(_ tool: String, _ arguments: [String: Any]) -> NaturalIntent? {
        func text(_ key: String) -> String? {
            let value = (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty || value.count > 180 || value.contains(where: \.isNewline) ? nil : value
        }
        switch tool {
        case "web_search":
            guard let query = text("query"), let site = SearchSite.named(text("site") ?? "google") else { return nil }
            return .search(query, site: site)
        case "play_video":
            return text("query").map { .playYouTube(query: $0) }
        case "browser":
            switch text("action") {
            case "new_tab": return .browserNav(.newTab)
            case "close_tab": return .browserNav(.closeTab)
            case "reopen_tab": return .browserNav(.reopenTab)
            case "next_tab": return .browserNav(.nextTab)
            case "previous_tab": return .browserNav(.previousTab)
            case "switch_tab": return text("tab").map { .switchTab($0) }
            case "back": return .browserNav(.back)
            case "forward": return .browserNav(.forward)
            case "reload": return .browserNav(.reload)
            case "address_bar": return .browserNav(.addressBar)
            default: return nil
            }
        case "media":
            switch text("action") {
            case "play_pause": return .media(.playPause)
            case "next_track": return .media(.nextTrack)
            case "previous_track": return .media(.previousTrack)
            case "volume_up": return .media(.volumeUp)
            case "volume_down": return .media(.volumeDown)
            case "mute": return .media(.mute)
            default: return nil
            }
        default: return nil
        }
    }

    /// Which of a reply's calls may still run before Glider looks at the screen again.
    /// Element numbers belong to the screen the model saw, and a loading page has nothing focused to type into.
    public struct Batch {
        private var positionsAreOld = false
        private var pageIsLoading = false

        public init() {}

        public func allows(_ tool: String) -> Bool {
            if screenFree.contains(tool) { return true }
            if tool == "press_keys" || tool == "type_text" { return !pageIsLoading }
            return !positionsAreOld
        }

        public mutating func finished(_ intent: NaturalIntent) {
            switch intent {
            case .media, .editKey: return
            case .openURL, .search, .playYouTube, .pickItem, .browserNav(.back), .browserNav(.forward), .browserNav(.reload):
                pageIsLoading = true
            default:
                pageIsLoading = false
            }
            positionsAreOld = true
        }
    }
}

extension NaturalIntent {
    /// Whether a command reaches outside the one app that Private mode is locked to.
    public func leavesApp(_ locked: String, isBrowser: Bool) -> Bool {
        func isOther(_ name: String?) -> Bool { name.map { $0.caseInsensitiveCompare(locked) != .orderedSame } ?? false }
        switch self {
        case .openApp(let name, _), .closeApp(let name, _): return isOther(name)
        case .openURL, .search, .playYouTube, .browserNav(.newTab): return !isBrowser
        case .windowLayout(.split), .windowLayout(.swapSides): return true
        case .windowLayout(.tile(_, let app)), .windowLayout(.minimize(let app)): return isOther(app)
        default: return false
        }
    }
}
