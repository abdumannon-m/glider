import Foundation

/// A correction can only replace a switch label. Never rewrite dictated text or message bodies.
public struct ToggleCorrection {
    private let first: Request
    private let final: Request
    private let revised: String

    public init?(_ text: String) {
        let words = Request.normalize(text).split(separator: " ").map(String.init)
        guard (5...28).contains(words.count), words[0] == "turn",
              ["on", "off"].contains(words[1]), !words.contains("then"), !words.contains("and"),
              let i = words.firstIndex(where: { ["no","sorry","actually"].contains($0) }),
              i > 2, i + 1 < words.count else { return nil }
        let prefix = words.prefix(2).joined(separator: " ") + " "
        let after = words[(i+1)...].joined(separator: " ")
        let replacement = after.hasPrefix("turn ") ? after : prefix + after
        guard let a = Request(words[..<i].joined(separator: " ")),
              let b = Request(replacement), a.role == .toggle, b.role == .toggle else { return nil }
        first = a
        final = b
        revised = replacement
    }

    public func resolve(_ items: [Candidate]) -> String? {
        guard first.matches(items).count == 1, final.matches(items).count == 1 else { return nil }
        return revised
    }
}
