import Foundation

/// Voice-customizable appearance for Glider's ChatGPT-style reply card.
public struct ReplyStyle: Equatable, Codable, Sendable {
    public var fontSize: Double
    public var cardWidth: Double
    public var cardMaxHeight: Double
    public var backgroundHex: String
    public var textHex: String
    public var accentHex: String
    public var cornerRadius: Double
    public var opacity: Double
    public var fontDesign: String   // "default", "rounded", "serif", "monospaced"
    public var alignment: String    // "leading", "center"
    public var themeIndex: Int

    public init(
        fontSize: Double, cardWidth: Double, cardMaxHeight: Double,
        backgroundHex: String, textHex: String, accentHex: String,
        cornerRadius: Double, opacity: Double, fontDesign: String,
        alignment: String, themeIndex: Int
    ) {
        self.fontSize = fontSize
        self.cardWidth = cardWidth
        self.cardMaxHeight = cardMaxHeight
        self.backgroundHex = backgroundHex
        self.textHex = textHex
        self.accentHex = accentHex
        self.cornerRadius = cornerRadius
        self.opacity = opacity
        self.fontDesign = fontDesign
        self.alignment = alignment
        self.themeIndex = themeIndex
    }

    public static let `default` = ReplyStyle(
        fontSize: 14.5,
        cardWidth: 356,
        cardMaxHeight: 260,
        backgroundHex: "#10131C",
        textHex: "#FFFFFF",
        accentHex: "#3B82F6",
        cornerRadius: 18,
        opacity: 0.92,
        fontDesign: "default",
        alignment: "leading",
        themeIndex: 0
    )

    public struct Theme: Equatable, Sendable {
        public let name: String
        public let backgroundHex: String
        public let textHex: String
        public let accentHex: String
    }

    public static let curatedThemes: [Theme] = [
        Theme(name: "Obsidian", backgroundHex: "#10131C", textHex: "#FFFFFF", accentHex: "#3B82F6"),
        Theme(name: "Sapphire", backgroundHex: "#0D2044", textHex: "#F4F9FF", accentHex: "#38BDF8"),
        Theme(name: "Ivory", backgroundHex: "#FAF8F2", textHex: "#14171F", accentHex: "#4F46E5"),
        Theme(name: "Emerald", backgroundHex: "#0B2922", textHex: "#F0FFF9", accentHex: "#34D399"),
        Theme(name: "Amethyst", backgroundHex: "#221238", textHex: "#FAF5FF", accentHex: "#A78BFA"),
        Theme(name: "Espresso", backgroundHex: "#26180D", textHex: "#FFF8EB", accentHex: "#FBBF24"),
    ]

    public func clamped() -> ReplyStyle {
        var copy = self
        copy.fontSize = min(32, max(11, copy.fontSize))
        copy.cardWidth = min(620, max(280, copy.cardWidth))
        copy.cardMaxHeight = min(460, max(150, copy.cardMaxHeight))
        copy.cornerRadius = min(28, max(6, copy.cornerRadius))
        copy.opacity = min(1.0, max(0.68, copy.opacity))
        if !["default", "rounded", "serif", "monospaced"].contains(copy.fontDesign) {
            copy.fontDesign = "default"
        }
        if !["leading", "center"].contains(copy.alignment) {
            copy.alignment = "leading"
        }
        return copy
    }

    /// Parses `#RRGGBB` into normalized `(r, g, b)` components.
    public static func rgb(_ hex: String) -> (Double, Double, Double)? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n"))
        guard clean.count == 6, let val = UInt32(clean, radix: 16) else { return nil }
        return (
            Double((val >> 16) & 0xFF) / 255.0,
            Double((val >> 8) & 0xFF) / 255.0,
            Double(val & 0xFF) / 255.0
        )
    }

    /// True when the background color is light (requiring dark ink for contrast).
    public var isLightBackground: Bool {
        guard let (r, g, b) = Self.rgb(backgroundHex) else { return false }
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.62
    }

    /// Merges a JSON style patch returned by the AI styling helper.
    public func applyingJSON(_ raw: String) -> ReplyStyle? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            cleaned = cleaned
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = cleaned.firstIndex(of: "{"),
            let end = cleaned.lastIndex(of: "}")
        else { return nil }
        guard let data = String(cleaned[start...end]).data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        var next = self
        if let n = (obj["font_size"] as? NSNumber)?.doubleValue { next.fontSize = n }
        if let n = (obj["card_width"] as? NSNumber)?.doubleValue { next.cardWidth = n }
        if let n = (obj["card_max_height"] as? NSNumber)?.doubleValue { next.cardMaxHeight = n }
        if let s = obj["background_hex"] as? String, Self.rgb(s) != nil { next.backgroundHex = s }
        if let s = obj["text_hex"] as? String, Self.rgb(s) != nil { next.textHex = s }
        if let s = obj["accent_hex"] as? String, Self.rgb(s) != nil { next.accentHex = s }
        if let n = (obj["corner_radius"] as? NSNumber)?.doubleValue { next.cornerRadius = n }
        if let n = (obj["opacity"] as? NSNumber)?.doubleValue { next.opacity = n }
        if let s = obj["font_design"] as? String { next.fontDesign = s.lowercased() }
        if let s = obj["alignment"] as? String { next.alignment = s.lowercased() }
        return next.clamped()
    }
}

public enum ReplyStyleAction: Equatable, Sendable {
    case dismiss
    case reset
    case apply(ReplyStyle)
    case aiRedesign(String)
}

public enum ReplyStyleCommand {
    private static let replyTargets: [String] = [
        "output", "reply", "replies", "answer", "response", "bubble", "card", "box", "popup", "text", "font", "result",
    ]

    private static let namedBackgrounds: [(keys: [String], bg: String, text: String, accent: String)] = [
        (["white", "light mode", "light theme", "light color", "light background", "bright"], "#FAF9F6", "#14171F", "#3B82F6"),
        (["cream", "warm", "beige", "paper", "parchment", "ivory"], "#FAF5E8", "#1F1A14", "#D97706"),
        (["black", "dark mode", "dark theme", "dark background", "obsidian"], "#10131C", "#FFFFFF", "#3B82F6"),
        (["navy", "midnight", "dark blue"], "#0B1B3B", "#F4F9FF", "#38BDF8"),
        (["blue", "sapphire", "sky"], "#112A5C", "#F4F9FF", "#60A5FA"),
        (["purple", "violet", "amethyst", "indigo"], "#24133D", "#FAF5FF", "#A78BFA"),
        (["green", "emerald", "forest", "mint"], "#0B2C24", "#F0FFF9", "#34D399"),
        (["red", "crimson", "burgundy", "maroon"], "#3A111A", "#FFF5F6", "#FB7185"),
        (["orange", "amber", "brown", "espresso"], "#2D190C", "#FFF7E6", "#FBBF24"),
        (["pink", "rose", "magenta"], "#361229", "#FFF5FA", "#F472B6"),
        (["teal", "cyan", "turquoise"], "#0B2933", "#ECFEFF", "#22D3EE"),
        (["gray", "grey", "slate", "charcoal"], "#1E2430", "#F8FAFC", "#94A3B8"),
        (["yellow", "gold"], "#FEF3C7", "#1C1917", "#D97706"),
    ]

    private static let namedTextColors: [(keys: [String], hex: String)] = [
        (["yellow", "gold"], "#FDE047"),
        (["green", "lime", "mint"], "#4ADE80"),
        (["cyan", "sky", "aqua"], "#38BDF8"),
        (["blue"], "#60A5FA"),
        (["white"], "#FFFFFF"),
        (["black", "dark"], "#14171F"),
        (["red", "coral"], "#FCA5A5"),
        (["orange", "amber"], "#FDBA74"),
        (["pink", "rose"], "#F9A8D4"),
        (["purple", "violet", "lavender"], "#C4B5FD"),
    ]

    /// Parses spoken commands to dismiss, reset, or redesign Glider's reply card.
    public static func parse(_ raw: String, current: ReplyStyle, hasVisibleReply: Bool) -> ReplyStyleAction? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 280 else { return nil }
        let stripped = ScreenMap.stripConversational(trimmed)
        let low = stripped.lowercased()
        let bare = low.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,;:"))

        // 1. Dismiss visible reply card
        if hasVisibleReply {
            let dismissPhrases: Set<String> = [
                "dismiss", "dismiss reply", "dismiss answer", "dismiss output", "dismiss that",
                "close reply", "close the reply", "close answer", "close the answer",
                "close output", "close the output", "close your output", "close your reply",
                "hide reply", "hide the reply", "hide answer", "hide the answer",
                "hide output", "hide the output", "hide your output", "hide your reply",
                "hide that", "clear reply", "clear answer", "clear output",
                "убери ответ", "скрой ответ", "закрой ответ",
            ]
            if dismissPhrases.contains(bare) { return .dismiss }
        }

        // 2. Reset reply card styling back to default
        let resetPhrases = [
            "reset reply style", "reset output style", "reset answer style", "reset the reply style",
            "reset your output", "reset your reply", "default reply style", "default output style",
            "default style", "default color", "reset style", "reset the color", "reset colors",
        ]
        if resetPhrases.contains(where: { bare == $0 || (hasVisibleReply && bare.contains($0)) }) {
            return .reset
        }

        // 3. Determine whether the user is talking about Glider's reply/output card
        let mentionsReplyExplicitly =
            low.contains("your output") || low.contains("your reply") || low.contains("your answer")
            || low.contains("your response") || low.contains("the output") || low.contains("the reply")
            || low.contains("the answer") || low.contains("reply card") || low.contains("reply box")
            || low.contains("reply bubble") || low.contains("output box") || low.contains("output card")
            || low.contains("redesign the reply") || low.contains("redesign your reply")
            || low.contains("redesign the output") || low.contains("redesign your output")
            || low.contains("style the reply") || low.contains("style your reply")
            || low.contains("change the reply") || low.contains("change your reply")
            || low.contains("change your output") || low.contains("change the output")

        let mentionsReplyWhenVisible = hasVisibleReply && (
            mentionsReplyExplicitly
            || replyTargets.contains(where: { low.contains($0) })
            || low.contains("make it bigger") || low.contains("make it larger")
            || low.contains("make it smaller") || low.contains("a little bit bigger")
            || low.contains("a bit bigger") || low.contains("slightly bigger")
            || low.contains("much bigger") || low.contains("even bigger")
            || low.contains("different color") || low.contains("different colour")
            || low.contains("another color") || low.contains("another colour")
            || low.contains("change color") || low.contains("change colour")
            || low.contains("change the color") || low.contains("change the colour")
            || low.contains("can't read") || low.contains("cannot read") || low.contains("hard to read")
            || low.contains("easier to read") || low.contains("redesign it") || low.contains("redesign this")
            || low.contains("make it wider") || low.contains("make it taller")
            || low.contains("make it light") || low.contains("make it dark")
            || low.contains("make it white") || low.contains("make it blue")
            || low.contains("make it green") || low.contains("make it purple")
            || low.contains("make it red") || low.contains("make it yellow")
            || low.contains("make it warm") || low.contains("make it cream")
            || low.contains("make it black") || low.contains("make it pink")
            || low.contains("make it orange") || low.contains("make it teal")
        )

        guard mentionsReplyExplicitly || mentionsReplyWhenVisible else { return nil }

        // Never steal browser zoom ("zoom in" / "zoom out") or writing-style rewrites when typing ("make it more formal")
        if low.contains("formal") || low.contains("casual") || low.contains("friendlier") || low.contains("translate") {
            return nil
        }

        // 4. Apply deterministic local style adjustments (supports combining size + color + font + layout in ONE phrase!)
        var next = current
        var changed = false

        // Size deltas
        if low.contains("much bigger") || low.contains("way bigger") || low.contains("huge") || low.contains("very big") || low.contains("much larger") {
            next.fontSize += 7
            next.cardWidth += 130
            next.cardMaxHeight += 110
            changed = true
        } else if low.contains("little bit bigger") || low.contains("little bigger") || low.contains("bit bigger") || low.contains("slightly bigger") || low.contains("slightly larger") {
            next.fontSize += 3.5
            next.cardWidth += 70
            next.cardMaxHeight += 60
            changed = true
        } else if low.contains("bigger") || low.contains("larger") || low.contains("increase font") || low.contains("increase the font") || low.contains("increase text") || low.contains("can't read") || low.contains("hard to read") || low.contains("easier to read") {
            next.fontSize += 5
            next.cardWidth += 95
            next.cardMaxHeight += 80
            changed = true
        } else if low.contains("little bit smaller") || low.contains("little smaller") || low.contains("bit smaller") || low.contains("slightly smaller") {
            next.fontSize -= 3
            next.cardWidth -= 55
            changed = true
        } else if low.contains("smaller") || low.contains("compact") || low.contains("decrease font") {
            next.fontSize -= 5
            next.cardWidth -= 85
            changed = true
        }

        if low.contains("wider") {
            next.cardWidth += 110
            changed = true
        } else if low.contains("narrower") {
            next.cardWidth -= 90
            changed = true
        }
        if low.contains("taller") {
            next.cardMaxHeight += 100
            changed = true
        }

        // Text-only color request ("yellow text", "green font", "text in cyan", "white letters")
        var matchedTextColor = false
        for (keys, hex) in namedTextColors {
            let asksTextColor = keys.contains(where: { k in
                low.contains("\(k) text") || low.contains("\(k) font") || low.contains("\(k) letters")
                    || low.contains("text \(k)") || low.contains("text in \(k)") || low.contains("font \(k)")
                    || low.contains("text to \(k)") || low.contains("font to \(k)")
            })
            if asksTextColor {
                next.textHex = hex
                matchedTextColor = true
                changed = true
                break
            }
        }

        func containsWord(_ haystack: String, _ phrase: String) -> Bool {
            let paddedHay = " " + haystack.replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression) + " "
            let paddedNeedle = " " + phrase + " "
            return paddedHay.contains(paddedNeedle)
        }

        // Background / theme color request
        var matchedBgColor = false
        for (keys, bg, text, accent) in namedBackgrounds {
            if keys.contains(where: { k in
                // Skip if this exact color word was ONLY used as a text-color modifier
                if matchedTextColor && (low.contains("\(k) text") || low.contains("\(k) font") || low.contains("text \(k)") || low.contains("text in \(k)") || low.contains("text to \(k)")) {
                    return false
                }
                return containsWord(low, k)
            }) {
                next.backgroundHex = bg
                if !matchedTextColor { next.textHex = text }
                next.accentHex = accent
                matchedBgColor = true
                changed = true
                break
            }
        }

        // Generic "different color / another color / change color" -> cycle cleanly to next curated high-contrast theme!
        if !matchedBgColor && !matchedTextColor && (
            low.contains("different color") || low.contains("different colour")
            || low.contains("another color") || low.contains("another colour")
            || low.contains("new color") || low.contains("new colour")
            || low.contains("change color") || low.contains("change colour")
            || low.contains("change the color") || low.contains("change the colour")
            || low.contains("different theme") || low.contains("another theme")
        ) {
            let nextIdx = (current.themeIndex + 1) % ReplyStyle.curatedThemes.count
            let theme = ReplyStyle.curatedThemes[nextIdx]
            next.themeIndex = nextIdx
            next.backgroundHex = theme.backgroundHex
            next.textHex = theme.textHex
            next.accentHex = theme.accentHex
            changed = true
        }

        // Typography, alignment, corners, transparency
        if low.contains("serif") { next.fontDesign = "serif"; changed = true }
        else if low.contains("rounded font") || low.contains("rounded text") { next.fontDesign = "rounded"; changed = true }
        else if low.contains("mono") || low.contains("code font") || low.contains("terminal font") { next.fontDesign = "monospaced"; changed = true }

        if low.contains("center") || low.contains("centre") { next.alignment = "center"; changed = true }
        else if low.contains("left align") || low.contains("align left") { next.alignment = "leading"; changed = true }

        if low.contains("sharper") || low.contains("square corner") { next.cornerRadius = 8; changed = true }
        else if low.contains("rounder") || low.contains("more rounded") { next.cornerRadius = 26; changed = true }

        if low.contains("more transparent") || low.contains("see through") { next.opacity = max(0.70, next.opacity - 0.14); changed = true }
        else if low.contains("solid") || low.contains("opaque") || low.contains("less transparent") { next.opacity = 1.0; changed = true }

        if changed {
            return .apply(next.clamped())
        }

        // Creative / open-ended redesign request ("redesign the reply to look like a retro terminal")
        if low.contains("redesign") || low.contains("style") || low.contains("look like") || low.contains("theme") {
            return .aiRedesign(stripped)
        }
        return nil
    }
}

/// Identifies direct ChatGPT-style questions (e.g. "Hey Glider, can you help me find the solution for 35×10?")
/// so Glider can answer immediately without running screen capture or clicking anything.
public struct ChatQuestion: Equatable, Sendable {
    public let query: String
    public let needsScreenContext: Bool
}

/// Forgiving wake-word matcher that handles real macOS on-device speech mishearings of "Hey Glider"
/// (e.g. "Pig glider", "Egg Glider", "A glider", "Hey, Glider", "Hey slider", "Hey lighter").
public enum WakeWordMatcher {
    private static let gliderWords: Set<String> = [
        "glider", "gliders", "glide", "глайдер", "глайдера",
    ]
    private static let homophonesAfterHey: Set<String> = [
        "glider", "gliders", "glide", "lighter", "slider", "clyde", "clyder",
        "guider", "rider", "blider", "collider", "gladiator", "глайдер",
    ]
    private static let heyWords: Set<String> = [
        "hey", "hi", "ok", "okay", "a", "egg", "pig", "pay", "play", "day",
        "say", "hay", "high", "eh", "эй", "хей", "окей", "привет",
    ]
    private static let leadFillers: Set<String> = [
        "oh", "uh", "um", "wait", "well", "so", "now", "okay", "ok",
    ]

    private static func bare(_ token: Substring) -> String {
        token.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .,!?;:\"'()[]«»"))
    }

    public static func strip(_ raw: String) -> (matched: Bool, command: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "") }
        let tokens = trimmed.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return (false, "") }

        let w0 = bare(tokens[0])
        let w1 = tokens.count > 1 ? bare(tokens[1]) : ""
        let w2 = tokens.count > 2 ? bare(tokens[2]) : ""

        var dropCount: Int?
        if gliderWords.contains(w0) {
            dropCount = 1
        } else if tokens.count >= 2 && (gliderWords.contains(w1) || (heyWords.contains(w0) && homophonesAfterHey.contains(w1))) {
            dropCount = 2
        } else if tokens.count >= 3 && leadFillers.contains(w0)
            && (gliderWords.contains(w2) || (heyWords.contains(w1) && homophonesAfterHey.contains(w2)))
        {
            dropCount = 3
        }

        guard let drop = dropCount else { return (false, trimmed) }
        guard drop < tokens.count else { return (true, "") }
        let restStart = tokens[drop].startIndex
        let rest = String(trimmed[restStart...])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,:;-"))
        return (true, rest)
    }
}

public enum ChatQuestionDetector {
    /// Action verbs/targets that indicate the user wants Glider to control the Mac rather than just chat.
    private static let macActionHints: [String] = [
        "open ", "click ", "tap ", "press ", "type ", "write in ", "write to ", "reply to ",
        "switch to ", "go to ", "goto ", "scroll ", "split ", "half screen", "snap ",
        "maximize ", "minimize ", "close tab", "new tab", "play ", "pause", "mute", "volume",
        "in safari", "in chrome", "in whatsapp", "in telegram", "in messages", "in gmail",
        "in mail", "in notes", "on youtube", "in youtube", "search youtube", "search google",
        "search mail", "search files", "send it", "send message", "list controls", "point at ",
        "fill fields", "turn on ", "turn off ", "enable ", "disable ",
    ]

    private static let screenContextHints: [String] = [
        "this page", "this screen", "my screen", "on screen", "on the screen", "this window",
        "this email", "this message", "this article", "this document", "this file",
        "this tab", "this video", "this chat", "what's on", "what is on", "summarize this",
        "read this", "explain this", "analyze this", "what does this say", "what does it say",
        "эту страницу", "этот экран", "это письмо", "прочитай это",
    ]

    private static let questionStarters: [String] = [
        "can you help me ", "could you help me ", "help me find ", "help me solve ", "help me calculate ",
        "help me understand ", "help me with ", "find the solution", "solution for ", "solution to ",
        "solve ", "calculate ", "compute ", "what is ", "what's ", "whats ", "what are ",
        "who is ", "who's ", "who was ", "when was ", "when is ", "where is ",
        "why is ", "why does ", "why do ", "how do i ", "how do you ", "how does ", "how many ",
        "how much ", "how long ", "how old ", "how far ", "how to ", "explain ", "tell me ",
        "define ", "convert ", "is it true ", "is there ", "are there ", "do you know ",
        "can you explain ", "can you tell me ", "can you solve ", "can you answer ", "can you write ",
        "can you ", "could you ", "write me ", "give me ", "suggest ", "compare ", "summarize ",
        "what does ", "what did ", "which ", "translate ", "what's up", "what up", "how are you",
        "сколько будет ", "сколько ", "помоги решить ", "объясни ", "что такое ", "кто такой ", "расскажи ",
    ]

    /// Strips only wake-word / interjection prefixes without destroying question words like "can you" or "help me".
    private static func stripWakeOnly(_ raw: String) -> (hadWake: Bool, rest: String) {
        let wake = WakeWordMatcher.strip(raw)
        var s = wake.command
        for filler in ["please ", "so ", "well ", "uh ", "um ", "oh "] where s.lowercased().hasPrefix(filler) {
            s = String(s.dropFirst(filler.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (wake.matched, s)
    }

    public static func detect(_ raw: String) -> ChatQuestion? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 600 else { return nil }
        let (hadGliderAddress, queryText) = stripWakeOnly(trimmed)
        let stripped = ScreenMap.stripConversational(trimmed)
        let queryLow = queryText.lowercased()
        let strippedLow = stripped.lowercased()
        guard !queryLow.isEmpty else { return nil }

        // Never hijack Mac control intents
        if NaturalIntent(stripped) != nil || DirectIntent(stripped) != nil || Shortcut(stripped) != nil {
            return nil
        }
        if macActionHints.contains(where: { queryLow.hasPrefix($0) || queryLow.contains($0) || strippedLow.hasPrefix($0) || strippedLow.contains($0) }) {
            return nil
        }

        let needsScreen = screenContextHints.contains(where: { queryLow.contains($0) })
        let looksQuestion = queryText.hasSuffix("?")
            || questionStarters.contains(where: { queryLow.hasPrefix($0) || strippedLow.hasPrefix($0) })
            || (hadGliderAddress && (
                queryLow.contains("solution") || queryLow.contains("answer") || queryLow.contains("times")
                || queryLow.contains("plus") || queryLow.contains("minus") || queryLow.contains("divided")
                || queryLow.contains("×") || queryLow.contains("*") || queryLow.contains("=")
            ))

        guard looksQuestion else { return nil }
        return ChatQuestion(query: queryText, needsScreenContext: needsScreen)
    }
}
