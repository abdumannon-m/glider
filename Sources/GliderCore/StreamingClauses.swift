import Foundation

/// Incrementally extracts completed, safe leading actions from live partial transcripts so Glider
/// can start acting on the first clause of a multi-action sentence while the user is still speaking
/// the rest (e.g. "Open Safari, open YouTube, and play A Star Is Born").
public struct StreamingClauseSplitter: Sendable {
    private var consumedWords = 0
    /// A command run at a short pause, kept until we know nothing was added to it.
    private var atPause: (command: String, start: Int)?

    public init() {}

    /// Part of this sentence is already running.
    public var hasStarted: Bool { consumedWords > 0 }

    public mutating func reset() {
        consumedWords = 0
        atPause = nil
    }

    private static let correctionStarts: Set<String> = [
        "no", "actually", "sorry", "instead", "wait", "never", "not", "cancel", "stop",
    ]

    private static let continuationPrepositions: Set<String> = [
        "in", "into", "on", "to", "for", "with", "from", "of", "at", "by", "about", "as",
    ]

    static let actionStarters: Set<String> = [
        "open", "go", "goto", "switch", "search", "google", "youtube", "play", "pause", "resume",
        "close", "reopen", "new", "next", "previous", "scroll", "click", "tap", "press", "type",
        "write", "send", "text", "message", "split", "half", "snap", "move", "put", "tile",
        "maximize", "maximise", "minimize", "minimise", "center", "swap", "zoom", "mute",
        "volume", "turn", "tell", "read", "summarize", "explain", "find", "show", "copy", "paste",
        "открой", "включи", "поставь", "закрой", "прокрути", "раздели", "напиши", "скажи",
    ]

    /// Only reversible, unambiguous local intents may ever fire early from partial speech.
    private static func isSafeStreamingIntent(_ intent: NaturalIntent) -> Bool {
        switch intent {
        case .openApp, .openURL, .switchTab, .windowLayout, .exitFullScreen, .media, .scroll:
            return true
        case .browserNav(let nav):
            return nav != .closeTab
        case .playYouTube, .editKey, .greeting, .search, .pickItem, .closeTabNamed, .closeApp, .again:
            return false
        }
    }

    /// Free text such as a search can run on over "and", so it is cut only where a complete command follows.
    private static func isFreeText(_ intent: NaturalIntent) -> Bool {
        switch intent {
        case .playYouTube, .search, .pickItem: return true
        default: return false
        }
    }

    /// Commands that a short pause already finishes. "split screen" or "open Google" may still grow, so they wait.
    private static func isCompleteAtPause(_ command: String) -> Bool {
        switch NaturalIntent(command) {
        case .openApp(_, let preferScreen):
            return !preferScreen && !couldGrow(command)
        case .openURL:
            return !couldGrow(command)
        case .browserNav(.newTab):
            return true
        case .media(let key):
            return key != .playPause
        case .windowLayout(.split(let left?, let right?)):
            return left != right
        default:
            return false
        }
    }

    private static func couldGrow(_ command: String) -> Bool {
        let words = command.lowercased().split(whereSeparator: \.isWhitespace).map { wordBare(String($0)) }
        return words.indices.contains { NaturalIntent.couldGrow(words[$0...].joined(separator: " ")) }
    }

    private static func isSplitClause(_ text: String) -> Bool {
        let low = text.lowercased()
        return low.contains("split") || low.contains("half screen") || low.contains("side by side")
            || low.contains("on the left") || low.contains("on the right")
            || low.contains("раздели экран")
    }

    private static func cleanClause(_ words: ArraySlice<String>) -> String {
        var s = words.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
        let low = s.lowercased()
        for lead in ["and then ", "then ", "and ", "и потом ", "потом ", "а затем ", "и "] where low.hasPrefix(lead) {
            s = String(s.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        return s
    }

    private static func wordBare(_ w: String) -> String {
        w.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?\"'"))
    }

    private static func hasBoundaryPunctuation(_ w: String) -> Bool {
        guard let last = w.last else { return false }
        return last == "," || last == "." || last == ";"
    }

    /// Inspect the latest partial transcript and return any safe completed leading clauses ready to enqueue NOW.
    public mutating func consumePartial(_ fullPartial: String) -> [String] {
        let rawWords = fullPartial.split(whereSeparator: \.isWhitespace).map(String.init)
        guard rawWords.count > consumedWords else { return [] }
        // If Apple Speech revised earlier words to be shorter than consumedWords, wait for more text.
        var emitted: [String] = []

        while true {
            let remaining = Array(rawWords[consumedWords...])
            // Need at least 2 words for clause 1 + at least 2 words already spoken for clause 2.
            guard remaining.count >= 4 else { break }
            // Never split a full phrase that already parses cleanly as ONE single NaturalIntent (e.g. two-app split).
            let fullRemainingStr = Self.cleanClause(remaining[...])
            if let whole = NaturalIntent(fullRemainingStr), case .windowLayout = whole {
                break
            }

            guard let split = Self.findEarliestSafeSplit(in: remaining, requireLookahead: true) else { break }
            emitted.append(split.clause)
            consumedWords += split.advanceWords
        }
        return emitted
    }

    /// Call when the speaker pauses briefly. Returns the command if it is already complete and safe to start.
    public mutating func commitAtPause(_ partial: String) -> String? {
        let words = partial.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > consumedWords else { return nil }
        let command = ScreenMap.stripConversational(Self.cleanClause(words[consumedWords...]))
        guard Self.isCompleteAtPause(command) else { return nil }
        atPause = (command, consumedWords)
        consumedWords = words.count
        return command
    }

    /// Extract all remaining clauses once the utterance finishes.
    public mutating func finish(_ finalText: String) -> [String] {
        let rawWords = finalText.split(whereSeparator: \.isWhitespace).map(String.init)
        if let early = atPause, rawWords.count > consumedWords {
            // "open YouTube" … "in a new tab" says nothing new; "open Safari" … "in split view" changes the command.
            let whole = ScreenMap.stripConversational(Self.cleanClause(rawWords[early.start...]))
            if let intent = NaturalIntent(whole) {
                consumedWords = rawWords.count
                return intent == NaturalIntent(early.command) ? [] : [whole]
            }
            if Self.continuationPrepositions.contains(Self.wordBare(rawWords[consumedWords])) {
                consumedWords = rawWords.count
                return [whole]
            }
        }
        let start = min(consumedWords, rawWords.count)
        let tailWords = Array(rawWords[start...])
        consumedWords = rawWords.count
        guard !tailWords.isEmpty else { return [] }
        return Self.splitChainedFinal(tailWords)
    }

    /// Split a completed multi-action utterance into sequential commands when leading clauses are safe NaturalIntents.
    public static func splitChainedFinal(_ text: String) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return splitChainedFinal(words)
    }

    private static func splitChainedFinal(_ words: [String]) -> [String] {
        var result: [String] = []
        var cursor = 0
        while cursor < words.count {
            let remaining = Array(words[cursor...])
            let wholeStr = cleanClause(remaining[...])
            if wholeStr.isEmpty { break }
            if let parts = NaturalIntent.browserFirst(wholeStr) {
                result += parts
                break
            }
            // Keep intact if the whole remaining string already resolves as a single NaturalIntent or ToggleCorrection.
            if NaturalIntent(wholeStr) != nil || ToggleCorrection(wholeStr) != nil {
                result.append(wholeStr)
                break
            }
            if let split = findEarliestSafeSplit(in: remaining, requireLookahead: false) {
                let clause = ScreenMap.stripConversational(split.clause)
                result += NaturalIntent.browserFirst(clause) ?? [clause]
                cursor += split.advanceWords
            } else {
                result.append(wholeStr)
                break
            }
        }
        return result
    }

    private static func findEarliestSafeSplit(
        in words: [String], requireLookahead: Bool
    ) -> (clause: String, advanceWords: Int)? {
        let minTail = requireLookahead ? 2 : 1
        guard words.count >= 2 + minTail else { return nil }

        for i in 1...(words.count - minTail) {
            let prevWord = words[i - 1]
            let nextWord = wordBare(words[i])
            if correctionStarts.contains(nextWord) { return nil }
            if continuationPrepositions.contains(nextWord) { continue }

            let candidate = cleanClause(words[..<i])
            guard !candidate.isEmpty else { continue }

            // Check whether `i` sits at a true clause boundary.
            var advance = i
            var isBoundary = false
            var hasConnector = true
            if nextWord == "then" || nextWord == "потом" || nextWord == "затем" {
                advance = i + 1
                isBoundary = true
            } else if nextWord == "and" || nextWord == "и" {
                guard i + 1 < words.count else { continue }
                let afterAnd = wordBare(words[i + 1])
                if correctionStarts.contains(afterAnd) { return nil }
                if afterAnd == "then" || afterAnd == "потом" {
                    advance = i + 2
                    isBoundary = true
                } else if !isSplitClause(candidate) && actionStarters.contains(afterAnd) {
                    advance = i + 1
                    isBoundary = true
                }
            } else if hasBoundaryPunctuation(prevWord) && actionStarters.contains(nextWord) {
                isBoundary = true
            } else if i >= 2 && actionStarters.contains(nextWord) {
                isBoundary = true
                hasConnector = false
            }

            guard isBoundary else { continue }
            let remainingAfterAdvance = words.count - advance
            guard remainingAfterAdvance >= minTail else { continue }
            if advance < words.count && correctionStarts.contains(wordBare(words[advance])) { return nil }

            if !requireLookahead, nextWord == "then", ControlWait(candidate) != nil { return (candidate, advance) }
            if !requireLookahead, hasConnector, NaturalIntent.browserFirst(candidate) != nil { return (candidate, advance) }
            guard let intent = NaturalIntent(candidate) else { continue }
            if requireLookahead {
                guard isSafeStreamingIntent(intent) else { continue }
            } else if isFreeText(intent) {
                guard hasConnector, NaturalIntent(cleanClause(words[advance...])) != nil else { continue }
            } else if intent == .greeting {
                continue
            }

            // Never cut a multi-word app/site name in half (e.g. "open google" when next word is "chrome" or "docs").
            let extended = cleanClause(words[...i])
            if NaturalIntent(extended) != nil { continue }

            return (candidate, advance)
        }
        return nil
    }
}
