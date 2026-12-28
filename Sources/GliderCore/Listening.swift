import Foundation

/// Joins a sentence that a pause cut in two: "play music from" … "Interstellar".
public struct UtteranceJoiner: Sendable {
    public enum Outcome: Equatable, Sendable {
        case run(String)
        case waitForMore(String)
    }

    /// Seconds to wait for the rest before giving up.
    public static let patience: TimeInterval = 5

    private var pending: (text: String, since: TimeInterval)?

    public init() {}

    public mutating func hear(_ text: String, at now: TimeInterval) -> Outcome {
        var full = text
        if let held = pending, now - held.since < Self.patience, !Self.isNewCommand(text) {
            full = held.text + " " + text
        }
        pending = nil
        guard Self.isCutOff(full) else { return .run(full) }
        pending = (full, now)
        return .waitForMore(full)
    }

    /// The unfinished sentence, once nothing more came. It is returned one time only.
    public mutating func expire(at now: TimeInterval) -> String? {
        guard let held = pending, now - held.since >= Self.patience else { return nil }
        pending = nil
        return held.text
    }

    public var isWaiting: Bool { pending != nil }

    public mutating func reset() { pending = nil }

    /// A lone name ("Claude") finishes the sentence; a full command ("open Telegram") replaces it.
    private static func isNewCommand(_ text: String) -> Bool {
        let words = words(text)
        return words.count > 1 && StreamingClauseSplitter.actionStarters.contains(words[0]) && NaturalIntent(text) != nil
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    private static let dangling: Set<String> = [
        "the", "a", "an", "my", "with", "from", "for", "to", "of", "and", "called", "named", "saying", "titled",
    ]

    /// "search for a channel called" has no name yet, so it must not be searched for.
    static func endsMidPhrase(_ text: String) -> Bool {
        words(text).last.map(dangling.contains) ?? false
    }

    /// Stricter than `SpeechEndpoint.isIncomplete`, because holding a finished command costs seconds, not milliseconds.
    static func isCutOff(_ text: String) -> Bool {
        let words = words(text)
        guard words.count > 1, let last = words.last, NaturalIntent(text) == nil else { return false }
        let questions: Set<String> = [
            "what", "who", "where", "when", "why", "how", "which", "is", "are", "was", "does", "did",
        ]
        if questions.contains(words[0]) { return false }
        let previous = words[words.count - 2]
        if dangling.contains(last) { return true }
        if last == "in" { return ["type", "write", "open"].contains(previous) }
        let verbs: Set<String> = ["search", "find", "type", "write", "open", "play", "say"]
        let leads: Set<String> = ["and", "then", "please", "you", "to", "now", "just", "bar", "box", "field"]
        return verbs.contains(last) && leads.contains(previous)
    }
}

/// One stray word ("Harbor", "Velvet") is usually background speech, not a command.
public enum VoiceNoise {
    private static let commandWords: Set<String> = [
        "yes", "no", "yeah", "yep", "nope", "ok", "okay", "sure", "continue", "stop", "cancel", "wait", "send", "submit",
        "enter", "return", "escape", "delete", "backspace", "save", "print", "done", "close", "quit", "open", "search",
        "click", "select", "help", "sleep", "lock", "screenshot", "translate", "summarize", "read", "reply", "confirm", "tab",
    ]

    /// - Parameter visibleLabels: what the screen shows. An empty list means Glider could not read it, so the word is kept.
    public static func isStray(_ text: String, visibleLabels: [String], answering: Bool) -> Bool {
        let words = Request.normalize(text).split(separator: " ").map(String.init)
        guard words.count == 1, let word = words.first, !answering, !visibleLabels.isEmpty else { return false }
        if commandWords.contains(word) || word.allSatisfy(\.isNumber) { return false }
        if NaturalIntent(text) != nil || NaturalIntent.resolveAppAlias(word) != nil { return false }
        return !visibleLabels.contains { Request.normalize($0).split(separator: " ").contains(Substring(word)) }
    }
}

/// "type hello and send": words to put in the focused field exactly as spoken.
public struct DirectTyping: Equatable, Sendable {
    public let text: String
    public let submit: Bool

    public init(text: String, submit: Bool) {
        self.text = text
        self.submit = submit
    }

    public init?(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = trimmed.lowercased()
        let prefixes = ["type in here ", "write in here ", "type here ", "type in ", "type ", "write "]
        guard let prefix = prefixes.first(where: low.hasPrefix) else { return nil }
        var body = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyLow = body.lowercased()
        guard !body.isEmpty, body.count <= 400 else { return nil }
        // "type hello into the search box" and "type in the subject line" name another place on screen.
        if bodyLow.contains(" into ") || (" " + bodyLow).contains(" in the ") { return nil }
        if prefix == "type in ", bodyLow.hasPrefix("the ") { return nil }
        if DictationComposer.hasInlineDirective(command) { return nil }
        var submit = false
        for suffix in [" and send", " and press enter", " and hit enter", " and press return", " then send", " then enter"]
        where bodyLow.hasSuffix(suffix) {
            body = String(body.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            submit = true
            break
        }
        guard !body.isEmpty else { return nil }
        self.init(text: body, submit: submit)
    }
}
