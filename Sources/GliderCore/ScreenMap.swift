import CoreGraphics
import Foundation

/// Compact, text-first representation of visible UI items and OCR text on screen.
/// Keeps stable element IDs when routing a smaller set of labels to the model.
public struct ScreenElement: Equatable, Sendable {
    public let id: Int
    public let label: String
    public let role: String
    public let x: Int
    public let y: Int
    public let rect: CGRect
    public let fromAX: Bool

    public init(id: Int, label: String, role: String, rect: CGRect, fromAX: Bool) {
        self.id = id
        self.label = label
        self.role = role
        self.rect = rect
        self.x = Int(rect.midX.rounded())
        self.y = Int(rect.midY.rounded())
        self.fromAX = fromAX
    }
}

public enum ScreenMap {
    /// Merge AX controls and Vision OCR text into a deduplicated, compact indexed list (max `limit` items).
    public static func build(ax: [Candidate], ocr: [Candidate], limit: Int = 180) -> [ScreenElement] {
        var out: [ScreenElement] = []
        var seen: [(String, CGPoint)] = []

        func clean(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
        }

        func add(_ c: Candidate, fromAX: Bool) {
            guard out.count < limit else { return }
            let raw = clean(c.label)
            guard raw.count >= 2, raw.count <= 90 else { return }
            let norm = Request.normalize(raw)
            guard !norm.isEmpty else { return }
            let center = c.center
            // Deduplicate identical labels at nearly the same screen position.
            if seen.contains(where: { $0.0 == norm && hypot($0.1.x - center.x, $0.1.y - center.y) < 36 }) {
                return
            }
            seen.append((norm, center))
            out.append(ScreenElement(
                id: out.count + 1,
                label: raw,
                role: fromAX ? c.role.rawValue : "text",
                rect: c.rect,
                fromAX: fromAX
            ))
        }

        for c in ax { add(c, fromAX: true) }
        for c in ocr { add(c, fromAX: false) }
        return out
    }

    /// Include relevant labels first. Preserve IDs, skip unrelated windows and omit obvious secrets.
    public static func shortlist(
        _ items: [ScreenElement], command: String, bounds: CGRect?, focusBounds: CGRect? = nil, limit: Int? = nil
    ) -> [ScreenElement] {
        let stop: Set<String> = [
            "open", "click", "the", "show", "and", "then", "type", "with", "please",
            "in", "on", "to", "for", "of", "a", "an", "my", "this", "that", "into",
        ]
        let normCmd = Request.normalize(command)
        let cmdWords = Set(normCmd.split(separator: " ").map(String.init))
        let query = cmdWords.subtracting(stop)
        let wantsInput = !cmdWords.isDisjoint(with: [
            "type", "write", "say", "saying", "send", "text", "message", "reply", "search", "ask", "fill", "enter",
        ])
        let wantsVideo = !cmdWords.isDisjoint(with: ["video", "play", "watch"]) && !cmdWords.contains("channel")
        let inputHints: Set<String> = ["message", "write", "search", "ask", "reply", "type", "chat", "comment", "compose"]
        var scored = [(ScreenElement, Int)]()
        var hasMatch = false
        for item in items {
            let point = CGPoint(x: item.rect.midX, y: item.rect.midY)
            guard bounds?.contains(point) != false, !item.label.lowercased().contains("sk-"),
                  !item.label.contains("••••") else { continue }
            let label = Request.normalize(item.label)
            let words = Set(label.split(separator: " ").map(String.init))
            let overlap = query.intersection(words).count
            if overlap > 0 { hasMatch = true }
            var score = overlap * 10 + (item.fromAX ? 2 : 0) + (item.role == "field" ? 2 : 0)
            if !query.isEmpty && query.isSubset(of: words) { score += 16 }
            if wantsInput && (item.role == "field" || !words.isDisjoint(with: inputHints)) {
                score += 6
            }
            // On YouTube, avoid clicking "Go to channel ..." avatar buttons when the user asks to open/play a video.
            if wantsVideo && (label.hasPrefix("go to channel") || label.contains("subscribe") || words.contains("channel")) {
                score -= 15
            }
            if let focusBounds, focusBounds.contains(point) {
                score += 3
            }
            scored.append((item, score))
        }
        scored.sort { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 > $1.1 }
        // With no matching word the order says little, so the model gets to see more of the screen.
        return scored.prefix(max(0, limit ?? (hasMatch ? 48 : 90))).map { $0.0 }
    }

    /// Compact wire representation sent to the text router.
    public static func serialize(_ elements: [ScreenElement]) -> String {
        elements.map { "\($0.id): \($0.label) [\($0.role) @\($0.x),\($0.y)]" }.joined(separator: "\n")
    }

    /// High-confidence on-device target match for simple single-target click/open/select commands.
    /// Returns nil whenever the request looks multi-step, ambiguous, or has weak confidence so AI handles it.
    public static func matchLocal(command: String, in elements: [ScreenElement]) -> ScreenElement? {
        let cleaned = stripConversational(command)
        let lower = cleaned.lowercased()
        // Never intercept multi-step or typing commands locally.
        if lower.contains(" and ") || lower.contains(" then ") || lower.contains(" type ") || lower.contains(" write ")
            || lower.contains(" search ") || lower.contains(" scroll ") || lower.contains(" message ")
        {
            return nil
        }

        let actionPrefixes = [
            "click on ", "click ", "tap on ", "tap ", "press ", "hit ", "open ", "select ", "go to ", "go back to ", "show me ",
        ]
        guard let prefix = actionPrefixes.first(where: { lower.hasPrefix($0) }) else { return nil }
        var target = String(cleaned.dropFirst(prefix.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!\"'"))
        for lead in ["the ", "my ", "that ", "this ", "a "] where target.lowercased().hasPrefix(lead) {
            target = String(target.dropFirst(lead.count))
        }
        // Strip trailing "in <appname>" context hint (e.g. "open SAT platform in antigravity").
        if let inRange = target.range(of: " in ", options: [.caseInsensitive, .backwards]) {
            let before = String(target[..<inRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let after = String(target[inRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if before.count >= 2 && after.split(separator: " ").count <= 2 {
                target = before
            }
        }

        for trail in [" button", " tab", " link", " icon", " menu", " item", " folder", " chat", " option"]
        where target.lowercased().hasSuffix(trail) && target.count > trail.count + 2 {
            target = String(target.dropLast(trail.count))
        }
        let qNorm = Request.normalize(target)
        let stopWords: Set<String> = ["the", "a", "an", "to", "of", "in", "on", "at", "for", "my", "this", "that"]
        let qTokens = qNorm.split(separator: " ").map(String.init).filter { !stopWords.contains($0) && $0.count >= 2 }
        guard !qNorm.isEmpty, !qTokens.isEmpty, qTokens.count <= 6 else { return nil }

        // Never promote a partial word or reversed substring to a physical click.
        // An exact target is cheap. A wrong match can open a different chat or account.
        let exact = elements.filter { Request.normalize($0.label) == qNorm }
        guard exact.count == 1 else { return nil }
        return exact[0]
    }

    public static func stripConversational(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = [
            "hey glider, ", "hey glider ", "ok glider, ", "ok glider ", "okay glider, ", "okay glider ",
            "glider, ", "glider ", "глайдер, ", "глайдер ", "эй глайдер, ", "эй глайдер ", "пожалуйста ",
            "all right, ", "all right ", "alright, ", "alright ",
            "okay, ", "okay ", "ok, ", "ok ", "no, ", "no ", "actually, ", "actually ",
            "wait, ", "wait ", "now, ", "now ", "so, ", "so ", "well, ", "well ",
            "oh, ", "oh ", "uh, ", "uh ", "um, ", "um ",
            "please ", "can you ", "could you ", "would you ",
            "go ahead and ", "help me ", "just ",
        ]
        var changed = true
        while changed {
            changed = false
            let lower = s.lowercased()
            if lower.hasPrefix("wait for ") { break }
            for p in prefixes where lower.hasPrefix(p) {
                let rest = String(s.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
                guard !rest.isEmpty else { break }
                s = rest
                changed = true
                break
            }
            if !changed, let request = requestAfterPraise(s) {
                s = request
                changed = true
            }
        }
        return s
    }

    /// "Very good, can you open Safari" → "can you open Safari". Praise goes only when a request follows it,
    /// so a dictated "Great job today" keeps every word.
    private static func requestAfterPraise(_ s: String) -> String? {
        let praise = [
            "very good", "good job", "good", "great job", "great", "perfect", "nice", "awesome", "excellent", "cool",
            "amazing", "thank you", "thanks", "yes", "yeah",
        ]
        let requests = ["can you ", "could you ", "would you ", "now ", "please "]
        let lower = s.lowercased()
        for p in praise where lower.hasPrefix(p) {
            let rest = s.dropFirst(p.count).drop(while: { " ,.!".contains($0) })
            guard rest.count < s.count - p.count else { continue }
            if requests.contains(where: { rest.lowercased().hasPrefix($0) }) { return String(rest) }
        }
        return nil
    }
}
