import Foundation
import GliderCore

extension Agent {
    /// Measure each call independently. A child span (such as approval) is part of its
    /// parent's elapsed time. Late replies cannot overwrite a cancelled row.
    func timed<T>(_ label: String, _ token: UInt64, verify: Bool = false, _ perform: () async throws -> T) async throws -> T {
        try check(token)
        let id = timeline.start(label)
        let before = times.verifications
        do {
            let value = try await perform()
            try check(token)
            timeline.end(id, verify && times.verifications > before ? .verified : .finished)
            return value
        } catch {
            timeline.end(id, error is CancellationError ? .cancelled : .failed)
            throw error
        }
    }
}

extension NaturalIntent {
    var timingLabel: String {
        switch self {
        case .openApp: return "Open app"
        case .openURL: return "Open page"
        case .playYouTube: return "Play video"
        case .search: return "Search site"
        case .pickItem: return "Choose result"
        case .switchTab: return "Select tab"
        case .closeTabNamed: return "Close tab"
        case .closeApp: return "Close app"
        case .again: return "Repeat action"
        case .exitFullScreen: return "Exit full screen"
        case .browserNav: return "Browser shortcut"
        case .media: return "Media control"
        case .scroll(let dy): return dy > 0 ? "Scroll down" : "Scroll up"
        case .editKey: return "Edit shortcut"
        case .windowLayout: return "Arrange windows"
        case .greeting: return "Greeting"
        }
    }
}

extension AgentAction {
    var timingLabel: String {
        switch self {
        case .click: return "Click control"
        case .typeText: return "Type text"
        case .pressKeys: return "Press keys"
        case .scroll: return "Scroll"
        case .move: return "Move pointer"
        case .pointAt: return "Highlight control"
        case .wait: return "Wait"
        }
    }
}
