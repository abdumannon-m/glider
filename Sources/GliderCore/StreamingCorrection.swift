import Foundation

/// One instance per utterance. An explicit revision invalidates the old plan immediately.
/// Only a complete, reversible replacement may run at a pause. Other text waits for finality.
public struct StreamingCorrection: Sendable {
    public enum Event: Equatable, Sendable {
        case partial, pause, final
    }
    public enum Update: Equatable, Sendable {
        case pass, hold, cancel, replace(String), append([String]), stop
    }
    private var original: String?
    private var committed: String?
    private var markerCount = 0
    public init() {}

    public mutating func update(_ raw: String, active: String?, event: Event) -> Update {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let bare = words.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let literal = ["type", "write", "dictate", "say", "send", "message", "text"]
        let literalStart = bare.firstIndex(where: literal.contains) ?? bare.count
        let markers = bare.indices.filter { i in
            guard i < literalStart else { return false }
            switch bare[i] {
            case "actually": return true
            case "instead": return i == 0 || i + 1 < bare.count
            case "no":
                return i + 1 < bare.count && ["open", "switch", "play", "make", "search", "the"].contains(bare[i + 1])
            default: return false
            }
        }
        guard let first = markers.first, let last = markers.last else {
            // A recognizer revision can withdraw a correction. Never resurrect the superseded plan.
            if original != nil { return committed == nil ? .hold : retract() }
            return .pass
        }
        let lead = words.prefix(first).joined(separator: " ")
        if first > 0 {
            let low = ScreenMap.stripConversational(lead).lowercased()
            guard !["type ", "write ", "dictate ", "say ", "send ", "message ", "text "].contains(where: low.hasPrefix),
                NaturalIntent(low) != nil || ControlWait(low) != nil
            else { return original == nil ? .pass : .hold }
            // "search for actually useful books" is a query, not a correction.
            if ["search ", "find ", "play ", "google ", "youtube "].contains(where: low.hasPrefix),
                !words[first - 1].hasSuffix(","), !words[first - 1].hasSuffix("."),
                !(first + 1 < bare.count && ["make", "search", "open", "play", "instead"].contains(bare[first + 1]))
            { return original == nil ? .pass : .hold }
        }
        guard let context = original ?? (lead.isEmpty ? active : lead) else { return .pass }
        let changed = original == nil || markers.count != markerCount
        original = context
        markerCount = markers.count
        var next = words.dropFirst(last + 1).joined(separator: " ")
        if bare.last == "instead", literalStart == bare.count, next.contains(" ") {
            next = words.dropFirst(last + 1).dropLast().joined(separator: " ")
        }
        let revision = TaskSteering("actually " + next, active: context)
        if revision == .stop { return .stop }
        guard case .replace(let command) = revision else {
            return changed || committed != nil ? retract() : .hold
        }
        if let prior = committed {
            if Self.same(prior, command) { return .hold }
            // The speaker kept going after the replacement ran at a pause.
            // Never run that same prefix a second time.
            let pieces = StreamingClauseSplitter.splitChainedFinal(command)
            if pieces.count > 1, Self.same(prior, pieces[0]) {
                return event == .final ? .append(Array(pieces.dropFirst())) : .hold
            }
            if !changed, event != .final, command.lowercased().hasPrefix(prior.lowercased() + " ") {
                return .hold
            }
        }
        var splitter = StreamingClauseSplitter()
        let early = event == .pause && splitter.commitAtPause(command) != nil
        if event == .final || early {
            guard !UtteranceJoiner.isCutOff(command), !["make it", "open", "play", "search", "the"].contains(Request.normalize(command))
            else { return retract() }
            committed = command
            return .replace(command)
        }
        return changed || committed != nil ? retract() : .hold
    }

    private mutating func retract() -> Update {
        committed = nil
        return .cancel
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        if let intent = NaturalIntent(a), intent == NaturalIntent(b) { return true }
        return a.trimmingCharacters(in: .punctuationCharacters).caseInsensitiveCompare(
            b.trimmingCharacters(in: .punctuationCharacters)) == .orderedSame
    }
}
