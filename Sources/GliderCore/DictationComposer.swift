import Foundation

/// Parses inline live-translation & smart dictation directives (e.g. "now continue in Russian ...",
/// "continue in Arabic ...", "type hello, now continue in Russian how are you, and send").
public enum DictationDirective: Equatable, Sendable {
    /// Switch active dictation translation language with no immediate text yet (`nil` resets to default/English).
    case setLanguage(String?)
    /// Compose/translate dictated text (and any inline actions like new line, delete, rewrite, send).
    case compose(instruction: String, preferredLanguage: String?)
    /// Instant local inline actions while focused in an editable field.
    case send
    case newLine
    case deleteLastWord
    case clearField
}

/// Structured step returned by the smart dictation composer.
public enum DictationStep: Equatable, Sendable {
    case insert(String)
    case replaceAll(String)
    case newLine
    case deleteLastWord
    case clearAll
    case send
}

public struct DictationPlan: Equatable, Sendable {
    public let steps: [DictationStep]
    public let activeLanguage: String?

    public init(steps: [DictationStep], activeLanguage: String?) {
        self.steps = steps
        self.activeLanguage = activeLanguage
    }

    /// Parses the JSON returned by the dictation composer model.
    public static func parse(json: String) -> DictationPlan? {
        var cleaned = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            cleaned = cleaned
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = cleaned.firstIndex(of: "{"),
            let end = cleaned.lastIndex(of: "}")
        else { return nil }
        let slice = String(cleaned[start...end])
        guard let data = slice.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawSteps = obj["steps"] as? [[String: Any]]
        else { return nil }

        var steps: [DictationStep] = []
        for item in rawSteps {
            guard let kind = (item["type"] as? String)?.lowercased() else { continue }
            switch kind {
            case "insert":
                if let text = item["text"] as? String, !text.isEmpty {
                    steps.append(.insert(text))
                }
            case "replace_all", "replace":
                if let text = item["text"] as? String {
                    steps.append(.replaceAll(text))
                }
            case "new_line", "newline":
                steps.append(.newLine)
            case "delete_last_word":
                steps.append(.deleteLastWord)
            case "clear_all", "clear":
                steps.append(.clearAll)
            case "send":
                steps.append(.send)
            default:
                continue
            }
        }
        guard !steps.isEmpty else { return nil }
        let rawLang = (obj["active_language"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let activeLang: String? = (rawLang == nil || rawLang!.isEmpty || rawLang!.lowercased() == "null" || rawLang!.lowercased() == "none")
            ? nil : rawLang
        return DictationPlan(steps: steps, activeLanguage: activeLang)
    }
}

public enum DictationComposer {
    public static let knownLanguages: [String: String] = [
        "english": "English",
        "russian": "Russian",
        "arabic": "Arabic",
        "french": "French",
        "spanish": "Spanish",
        "german": "German",
        "italian": "Italian",
        "portuguese": "Portuguese",
        "chinese": "Chinese",
        "mandarin": "Chinese",
        "japanese": "Japanese",
        "korean": "Korean",
        "turkish": "Turkish",
        "kazakh": "Kazakh",
        "uzbek": "Uzbek",
        "hindi": "Hindi",
        "polish": "Polish",
        "ukrainian": "Ukrainian",
        "dutch": "Dutch",
        "hebrew": "Hebrew",
        "persian": "Persian",
        "farsi": "Persian",
        "indonesian": "Indonesian",
        "vietnamese": "Vietnamese",
        "thai": "Thai",
        "русский": "Russian",
        "русском": "Russian",
        "английский": "English",
        "английском": "English",
        "арабский": "Arabic",
        "арабском": "Arabic",
        "французский": "French",
        "французском": "French",
        "испанский": "Spanish",
        "испанском": "Spanish",
        "немецкий": "German",
        "немецком": "German",
        "казахский": "Kazakh",
        "казахском": "Kazakh",
        "узбекский": "Uzbek",
        "узбекском": "Uzbek",
        "турецкий": "Turkish",
        "турецком": "Turkish",
    ]

    private static let switchPrefixes: [String] = [
        "now continue in ", "continue in ", "continue writing in ", "keep writing in ",
        "now write in ", "write in ", "now type in ", "type in ",
        "now say in ", "say in ", "now reply in ", "reply in ",
        "now switch to ", "switch to ", "switch language to ", "switch back to ",
        "go back to ", "back to ", "translate to ", "translate into ", "translate this to ",
        "translate this into ", "translate it to ", "translate it into ",
        "теперь продолжай на ", "продолжай на ", "продолжи на ", "теперь пиши на ", "пиши на ",
        "переведи на ",
    ]

    /// These count only when a language follows: "switch to Russian", never "switch to Safari".
    private static let languageMarkers: [String] = [
        "continue in ", "continue writing in ", "keep writing in ",
        "now write in ", "write in ", "now type in ", "say in ",
        "switch to ", "translate to ", "translate into ",
        "продолжай на ", "продолжи на ", "пиши на ", "переведи на ",
    ]

    private static let inlineMarkers: [String] = [
        "back to english", "in russian", "in arabic", "in french",
        "in spanish", "in german", "in turkish", "in kazakh", "in uzbek",
        "in chinese", "in japanese", "in korean", "in italian", "in portuguese",
        "translate that", "translate this",
        "new line", "next line", "line break", "new paragraph",
        "delete last word", "make it more formal", "make it formal",
        "make it casual", "make it friendlier", "make it shorter", "make it polite",
        "rewrite ", "rephrase ",
    ]

    /// True if a typing/reply command contains inline translation, language switches, or editing actions
    /// that must NOT be typed literally as English words.
    public static func hasInlineDirective(_ text: String) -> Bool {
        let low = text.lowercased()
        if inlineMarkers.contains(where: { low.contains($0) }) { return true }
        return languageMarkers.contains { marker in
            guard let found = low.range(of: marker) else { return false }
            let next = low[found.upperBound...].split(whereSeparator: \.isWhitespace).first ?? ""
            return knownLanguages[next.trimmingCharacters(in: .punctuationCharacters)] != nil
        }
    }

    /// True when the sentence tells Glider to go somewhere ("…can you go to Safari and…"), so it must be run, not typed.
    static func namesAnAppToOpen(_ text: String) -> Bool {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
        for (i, word) in words.enumerated() {
            var target: Int?
            if word == "open" || word == "launch" { target = i + 1 }
            if ["go", "switch"].contains(word), i + 1 < words.count, words[i + 1] == "to" { target = i + 2 }
            // "can you open YouTube" is an order; "I told him to open YouTube" is part of the message.
            let before = words[..<i].suffix(2)
            let isOrder = i == 0 || ["please", "now", "then", "just"].contains(words[i - 1])
                || (before.last == "you" && ["can", "could", "would", "will"].contains(before.first ?? ""))
            guard isOrder, var start = target else { continue }
            if start < words.count, words[start] == "the" { start += 1 }
            for length in 1...3 where start + length <= words.count {
                if NaturalIntent.isAppOrSiteName(words[start..<(start + length)].joined(separator: " ")) { return true }
            }
        }
        return false
    }

    /// True if the utterance targets a specific named recipient/field (e.g. "reply to Alex in WhatsApp ..."),
    /// meaning ScreenMap should focus that chat first instead of typing into whatever is currently focused.
    public static func targetsAnotherControl(_ text: String) -> Bool {
        let low = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let targetHints = [
            "reply to ", "write to ", "message ", "text ", "email ",
            " into the ", " in the ", " in whatsapp", " in telegram", " in messages",
            " in gmail", " in slack", " on whatsapp", " on telegram",
        ]
        return targetHints.contains(where: { low.hasPrefix($0) || low.contains($0) })
    }

    /// Analyze a voice utterance when an editable text box is currently focused.
    public static func parseFocused(_ raw: String, activeLanguage: String?) -> DictationDirective? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 900 else { return nil }
        let stripped = ScreenMap.stripConversational(trimmed)
        let low = stripped.lowercased()
        let bare = low.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,;:"))

        // 1. Instant local inline editing actions inside a focused text field
        switch bare {
        case "send", "send it", "send this", "send message", "send the message", "press enter", "hit enter", "отправь", "отправить":
            return .send
        case "new line", "next line", "line break", "новая строка":
            return .newLine
        case "delete last word", "remove last word", "erase last word", "удали последнее слово":
            return .deleteLastWord
        case "clear all", "clear text", "clear field", "clear message", "delete all", "erase all", "start over", "очисти", "удали всё", "удали все":
            return .clearField
        case "stop translating", "normal mode", "stop translation", "back to normal":
            return .setLanguage(nil)
        default:
            break
        }

        // Never hijack commands that explicitly target another chat/field/app
        if targetsAnotherControl(stripped) { return nil }
        // Never type a Mac command into the message being written.
        if NaturalIntent(stripped) != nil || namesAnAppToOpen(stripped) { return nil }

        // 2. Leading language-switch directive:
        //    - "now continue in Russian" -> .setLanguage("Russian")
        //    - "now continue in Russian, how are you doing" -> .compose(..., preferredLanguage: "Russian")
        //    - "back to English" -> .setLanguage(nil)
        for prefix in switchPrefixes where low.hasPrefix(prefix) {
            let after = String(stripped.dropFirst(prefix.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,:;-"))
            let tokens = after.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let firstRaw = tokens.first else { continue }
            let firstKey = firstRaw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?\"'"))
            guard let lang = knownLanguages[firstKey] else { continue }
            // Pure language switch with no dictated text after it
            if tokens.count == 1 || (tokens.count == 2 && ["language", "please", "now", "языке", "язык"].contains(tokens[1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!")))) {
                let resetToDefault = (lang == "English" && (prefix.contains("back") || prefix.contains("switch")))
                return .setLanguage(resetToDefault ? nil : lang)
            }
            // Language switch WITH payload right after it
            return .compose(instruction: stripped, preferredLanguage: lang)
        }

        // 3. Inline rewrite / transform on the active draft ("make it more formal", "translate this to Russian", "rewrite it shorter")
        let draftRewritePrefixes = [
            "make it ", "make this ", "rewrite ", "rephrase ", "translate this ", "translate that ",
            "translate it ", "translate all ", "translate everything ", "fix grammar", "fix the grammar",
            "add emojis", "add an emoji",
        ]
        if draftRewritePrefixes.contains(where: { low.hasPrefix($0) }) {
            return .compose(instruction: stripped, preferredLanguage: activeLanguage)
        }

        // 4. Explicit dictation ("type ...", "write ...", "say ...") that contains inline language switches/actions
        //    OR happens while a target translation language is already active.
        let typePrefixes = ["type ", "write ", "type in ", "say ", "dictate ", "continue ", "add "]
        if typePrefixes.contains(where: { low.hasPrefix($0) }) {
            if hasInlineDirective(stripped) || activeLanguage != nil {
                return .compose(instruction: stripped, preferredLanguage: activeLanguage)
            }
        }

        // 5. Mid-sentence inline directive even without a leading "type" verb
        //    (e.g. "I am testing Glider, now continue in Russian how are you")
        if hasInlineDirective(stripped) {
            // Avoid stealing genuine questions ("what is hello in Russian?")
            let questionStarts = ["what ", "what's ", "how ", "who ", "why ", "when ", "where ", "can you explain", "tell me "]
            if !questionStarts.contains(where: { low.hasPrefix($0) }) && !stripped.hasSuffix("?") {
                return .compose(instruction: stripped, preferredLanguage: activeLanguage)
            }
        }

        // 6. Active translation language mode: user previously switched to Russian/Arabic and is now speaking
        //    the next sentence directly while still inside the same focused chat/text box!
        if let activeLanguage {
            // Never swallow Mac commands or questions to Glider!
            if NaturalIntent(stripped) != nil || DirectIntent(stripped) != nil || Shortcut(stripped) != nil {
                return nil
            }
            let commandStarts = [
                "open ", "click ", "tap ", "press ", "close ", "switch ", "go to ", "scroll ",
                "split ", "maximize ", "minimize ", "pause", "play ", "mute", "volume ",
                "what ", "what's ", "who ", "how ", "why ", "when ", "where ", "summarize ", "read ",
                "find ", "search ", "list ", "point ",
            ]
            if !commandStarts.contains(where: { low.hasPrefix($0) }) && !stripped.hasSuffix("?") {
                return .compose(instruction: stripped, preferredLanguage: activeLanguage)
            }
        }

        return nil
    }

    /// True if the bundle ID belongs to a chat/messaging app where plain Return sends the message
    /// and Shift+Return inserts a new line.
    public static func isChatApp(bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased() else { return false }
        let chatHints = [
            "whatsapp", "telegram", "mobilesms", "imessage", "slack", "discord",
            "messenger", "signal", "viber", "wechat", "line", "teams", "zoom", "chatgpt", "claude",
        ]
        return chatHints.contains(where: { id.contains($0) })
    }
}
