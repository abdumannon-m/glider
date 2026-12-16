import CoreGraphics
import Foundation

public enum Role: String, Sendable {
    case row, button, field, toggle, link, label, tab
}

public struct Candidate: Equatable, Sendable {
    public let label: String
    public let role: Role
    public let rect: CGRect
    public let state: Bool?
    public init(_ label: String, _ role: Role, _ rect: CGRect, state: Bool? = nil) {
        self.label = label
        self.role = role
        self.rect = rect
        self.state = state
    }
    public var center: CGPoint { .init(x: rect.midX, y: rect.midY) }
}

public struct Request: Sendable {
    public enum Verb: Equatable, Sendable {
        case point, open, select, press, focus
        case toggle(Bool?)
    }
    public let verb: Verb
    public let query: String
    public let role: Role?
    public static func normalize(_ s: String) -> String {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    public init?(_ command: String) {
        var q = Self.normalize(command)
        if q.hasPrefix("please ") { q.removeFirst(7) }
        if q.hasSuffix(" please") { q.removeLast(7) }
        var role: Role?
        let patterns: [(String, Verb)] = [
            ("where is ", .point), ("point at ", .point), ("show me ", .point),
            ("turn on ", .toggle(true)), ("turn off ", .toggle(false)),
            ("enable ", .toggle(true)), ("disable ", .toggle(false)), ("flip ", .toggle(nil)),
            ("toggle ", .toggle(nil)),
            ("put my cursor in ", .focus), ("click into ", .focus), ("focus ", .focus),
            ("open the email from ", .select), ("open the message from ", .select),
            ("open ", .open), ("select ", .select), ("click on ", .press), ("click ", .press),
            ("press ", .press), ("i want to ", .press),
        ]
        if let (prefix, action) = patterns.first(where: { q.hasPrefix($0.0) }) {
            q.removeFirst(prefix.count)
            verb = action
            if prefix.hasSuffix("from ") { role = .row }
        } else if q.hasPrefix("download ") || q.hasPrefix("change ") {
            verb = .press
        } else {
            return nil
        }
        for term in ["the ", "my "] where q.hasPrefix(term) { q.removeFirst(term.count) }
        if q.hasSuffix(" just show me") { q.removeLast(" just show me".count) }
        for (suffix, kind) in [
            (" folder", Role.row), (" button", .button), (" switch", .toggle),
            (" box", .field), (" field", .field), (" area", .field), (" tab", .tab),
            (" key on this on screen keyboard", .button),
        ] where q.hasSuffix(suffix) {
            q.removeLast(suffix.count)
            role = kind
            break
        }
        if case .toggle = verb { role = .toggle }
        if verb == .focus { role = .field }
        if q.range(of: #"^\d+(st|nd|rd|th)$"#, options: .regularExpression) != nil { q.removeLast(2) }
        q = q.replacingOccurrences(of: " my ", with: " ")
        guard q.count >= 2, q.count <= 180 else { return nil }
        self.role = role
        self.query = q
    }
    public func matches(_ candidates: [Candidate], ocr: Bool = false) -> [Int] {
        let exact = candidates.indices.filter { i in
            let c = candidates[i]
            if !ocr, let role, c.role != role { return false }
            let raw = c.label
            let name = Self.normalize(raw).replacingOccurrences(of: " my ", with: " ")
            if name == query { return true }
            guard c.role == .row || ocr else { return false }
            let stem = raw.replacingOccurrences(
                of: #"(?i)\.(pdf|docx?|xlsx?|pptx?|txt|md|jpg|png|key|csv|pages|numbers)$"#, with: "",
                options: .regularExpression)
            return Self.normalize(stem) == query
        }
        guard exact.isEmpty, !ocr, role == .toggle, case .toggle = verb else { return exact }
        // Speech recognition sometimes inflects a switch title after "enable".
        // Preserve literal titles and require a unique, complete alternate title.
        let forms = ["showing": "show", "hiding": "hide", "displaying": "display"]
        let words = query.split(separator: " ")
        guard words.count >= 2, let base = forms[String(words[0])] else { return [] }
        let alternative = base + " " + words.dropFirst().joined(separator: " ")
        return candidates.indices.filter {
            candidates[$0].role == .toggle && Self.normalize(candidates[$0].label) == alternative
        }
    }
    public func ocrIndex(_ items: [Candidate]) -> Int? {
        // Text alone does not establish the location of a switch or field.
        if role == .field || role == .toggle { return nil }
        let found = matches(items, ocr: true)
        return found.count == 1 ? found[0] : nil
    }
}

public struct TurnGuard {
    public private(set) var epoch: UInt64 = 0
    public private(set) var responseID: String?
    public init() {}
    @discardableResult public mutating func invalidate() -> UInt64 {
        epoch &+= 1
        responseID = nil
        return epoch
    }
    public mutating func bind(_ id: String, to token: UInt64) -> Bool {
        guard epoch == token, responseID == nil, !id.isEmpty else { return false }
        responseID = id
        return true
    }
    public func accepts(_ token: UInt64, _ id: String? = nil) -> Bool {
        token == epoch && (id == nil || id == responseID)
    }
}
