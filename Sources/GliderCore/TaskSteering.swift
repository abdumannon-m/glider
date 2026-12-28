import Foundation

/// Only interpret complete user instructions. Never run this parser on model output or page text.
public enum TaskSteering: Equatable, Sendable {
    case stop, discard, pause, resume, replace(String), interrupt(String), dropPrevious

    public init?(_ text: String, active: String?) {
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?"))
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = words.lowercased()
        switch lower.trimmingCharacters(in: trim) {
        case "stop", "stop glider", "cancel", "never mind", "nevermind", "стоп", "отмена": self = .stop
        case "scratch that", "cancel task", "cancel this task": self = .discard
        case "pause task", "pause this task": self = .pause
        case "resume task", "resume the task": self = .resume
        case "drop previous task", "cancel previous task", "forget the previous task": self = .dropPrevious
        default:
            if lower.hasPrefix("interrupt with ") {
                let child = String(words.dropFirst("interrupt with ".count)).trimmingCharacters(in: .whitespaces)
                guard !child.isEmpty else { return nil }
                self = .interrupt(child)
                return
            }
            for ending in [" then come back", " then resume"] where lower.hasSuffix(ending) && active != nil {
                var child = String(words.dropLast(ending.count)).trimmingCharacters(in: trim)
                if child.lowercased().hasSuffix(" first") { child = String(child.dropLast(6)) }
                guard let intent = NaturalIntent(child) else { continue }
                switch intent {
                case .openApp, .openURL, .windowLayout, .browserNav, .media:
                    self = .interrupt(child)
                    return
                default: break
                }
            }
            guard let active else { return nil }
            let prefixes = ["actually", "instead", "scratch that", "no,", "change of plan"]
            guard let prefix = prefixes.first(where: { lower.hasPrefix($0 + " ") || lower.hasPrefix($0 + ",") }) else {
                return nil
            }
            let next = String(words.dropFirst(prefix.count).drop(while: { $0.isWhitespace || $0 == "," }))
            guard !next.isEmpty else { self = .discard; return }
            if let control = TaskSteering(next, active: nil) { self = control; return }

            // An ordinal correction should keep the original kind of result.
            let body = next.lowercased().hasPrefix("make it ") ? String(next.dropFirst(8)) : next
            if case .pickItem(let previous) = NaturalIntent(active),
                case .pickItem(let pick) = NaturalIntent("open " + body),
                pick.kind == .any, case .position = pick.target, previous.kind != .any
            {
                let noun: String
                switch previous.kind {
                case .video: noun = "video"
                case .result: noun = "result"
                case .link: noun = "link"
                case .any: noun = "one"
                }
                self = .replace("open " + body.split(separator: " ").dropLast().joined(separator: " ") + " " + noun)
            } else if next.lowercased().hasPrefix("make it "), case .openURL(let url, _, _) = NaturalIntent(active),
                let site = SearchSite.at(url), url.absoluteString.hasPrefix(site.searchPrefix)
            {
                self = .replace("search " + site.label + " for " + body)
            } else if next.lowercased().hasPrefix("make it "), case .search(_, let site) = NaturalIntent(active) {
                self = .replace("search " + (site.map { $0.label + " " } ?? "") + "for " + body)
            } else {
                self = .replace(next)
            }
        }
    }
}
