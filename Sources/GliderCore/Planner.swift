import Foundation

public enum PlanStep: Equatable {
    case control(String)
    case edit(String, String)
    public var query: Request? {
        switch self {
        case .control(let text): return Request(text)
        case .edit(let name, _): return Request("Focus \(name) field")
        }
    }
    public var kind: String {
        switch self {
        case .edit: return "edit"
        case .control:
            switch query?.verb {
            case .toggle(let on?): return on ? "enable" : "disable"
            case .focus: return "focus"
            default: return "other"
            }
        }
    }
}

public enum Planner {
    public static func canonical(_ input: String) -> String {
        let s = Request.normalize(input)
        let text = s.hasPrefix("please ") ? String(s.dropFirst(7)) : s
        for (prefix, verb) in [
            ("switch on ", "enable "), ("switch off ", "disable "), ("focus on ", "focus "),
            ("put the cursor in ", "focus "), ("place the cursor in ", "focus "),
        ] where text.hasPrefix(prefix) {
            return verb + text.dropFirst(prefix.count)
        }
        for (prefix,on) in [("check the box for ",true), ("uncheck the box for ",false), ("check the checkbox for ",true),("uncheck the checkbox for ",false)] where text.hasPrefix(prefix) {
            return (on ? "enable " : "disable ") + text.dropFirst(prefix.count)
        }
        for prefix in ["set the ", "set "] where text.hasPrefix(prefix) {
            for (suffix,on) in [(" to on",true),(" to off",false),(" to enabled",true),(" to disabled",false)] where text.hasSuffix(suffix) && text.count > prefix.count + suffix.count {
                return (on ? "enable " : "disable ") + text.dropFirst(prefix.count).dropLast(suffix.count)
            }
        }
        if text.hasPrefix("turn on ") || text.hasPrefix("turn off ") { return input }
        for verb in ["switch ", "turn ", "make sure "] where text.hasPrefix(verb) {
            for (suffix, on) in [
                (" is enabled", true), (" is disabled", false), (" is on", true), (" is off", false),
                (" on", true), (" off", false),
            ] where text.hasSuffix(suffix) && text.count > verb.count + suffix.count {
                return (on ? "enable " : "disable ") + text.dropFirst(verb.count).dropLast(suffix.count)
            }
        }
        for (prefix, on) in [("activate ", true), ("deactivate ", false)]
        where text.hasPrefix(prefix) && text.hasSuffix(" switch") {
            return (on ? "enable " : "disable ") + text.dropFirst(prefix.count)
        }
        return input
    }
    public static func field(_ raw: String) -> WindowCommand? {
        let lower = raw.lowercased()
        if lower.hasPrefix("fill ") {
            guard let sep = raw.range(of: " with ", options: .caseInsensitive) else { return .invalid }
            var label = String(raw[..<sep.lowerBound].dropFirst(5))
            if label.lowercased().hasSuffix(" field") { label.removeLast(6) }
            return WindowCommand("Set \(label) field to \(raw[sep.upperBound...])") ?? .invalid
        }
        if lower.hasPrefix("enter "), lower.hasSuffix(" field") {
            guard let sep = raw.range(of: " in ", options: [.caseInsensitive, .backwards]) else {
                return .invalid
            }
            return WindowCommand("Set \(raw[sep.upperBound...]) to \(raw[..<sep.lowerBound].dropFirst(6))")
                ?? .invalid
        }
        return WindowCommand(raw)
    }
    // nil denotes one command. Empty denotes an unsafe/unsupported chain, never a cloud fallback.
    public static func chain(_ text: String) -> [PlanStep]? {
        if text.lowercased().hasPrefix("fill fields ") {
            let pairs = text.dropFirst(12).components(separatedBy: " | ")
            guard (1...5).contains(pairs.count) else { return [] }
            var steps = [PlanStep]()
            var seen = Set<String>()
            for pair in pairs {
                let parts = pair.components(separatedBy: " = ")
                guard parts.count == 2, !parts[0].lowercased().contains(" field to "),
                    let command = WindowCommand("Set \(parts[0]) field to \(parts[1])"),
                    case .replace(let name, let value) = command,
                    seen.insert(Request.normalize(name)).inserted
                else { return [] }
                steps.append(.edit(name, value))
            }
            return steps
        }
        guard text.range(of: " then ", options: .caseInsensitive) != nil else { return nil }
        let parts = text.replacingOccurrences(of: " and then ", with: " then ", options: .caseInsensitive)
            .replacingOccurrences(of: " then ", with: " then ", options: .caseInsensitive).components(
                separatedBy: " then ")
        guard (2...5).contains(parts.count) else { return [] }
        var result = [PlanStep]()
        var seen = Set<String>()
        for (i, part) in parts.enumerated() {
            let raw = part.trimmingCharacters(in: .whitespaces)
            let step: PlanStep
            if let command = field(raw) {
                // Values may themselves contain "then". Never treat the remainder as instructions.
                guard i == parts.count - 1, case .replace(let label, let value) = command else { return [] }
                step = .edit(label, value)
            } else {
                step = .control(canonical(raw))
            }
            guard let q = step.query, step.kind != "other", seen.insert(q.query).inserted else { return [] }
            result.append(step)
        }
        return result
    }
    public static func ranked(_ query: Request, in items: [Candidate], limit: Int = 12) -> [Int] {
        let digits = { (s: String) in s.split { !$0.isNumber }.map(String.init) }
        let numbers = digits(query.query)
        let words = Set(query.query.split(separator: " "))
        var scored = [(Int, Int)]()
        for (i, c) in items.enumerated() where query.role == nil || query.role == c.role {
            let name = Request.normalize(c.label)
            guard numbers == digits(name) else { continue }
            let tokens = Set(name.split(separator: " "))
            let common = words.intersection(tokens).count
            let score = (name == query.query ? 10000 : 0) + 100 * common / max(1, words.union(tokens).count)
            scored.append((i, score))
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(max(0, limit)).map(\.0)
    }
    // Responses select from per-step lists only. The model cannot invent verbs or parameters.
    public static func choices(_ response: String, lists: [[Int]], items: [Candidate]) -> [Int]? {
        guard let ids = try? JSONDecoder().decode([Int].self, from: Data(response.utf8)),
            ids.count == lists.count, Set(ids).count == ids.count
        else { return nil }
        for (id, list) in zip(ids, lists) {
            guard list.contains(id), items.indices.contains(id) else { return nil }
            let c = items[id]
            guard
                items.filter({ $0.role == c.role && Request.normalize($0.label) == Request.normalize(c.label) })
                    .count == 1
            else { return nil }
        }
        return ids
    }
}
