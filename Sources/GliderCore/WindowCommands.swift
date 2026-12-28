import Foundation

/// These requests are resolved entirely on the Mac, including on a miss.
public enum WindowCommand: Equatable {
    case list, changes
    case point(Int)
    case activate(Int)
    case replace(label: String, value: String)
    case invalid
    public init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        if lower.hasPrefix("set "), let sep = raw.range(of: " field to ", options: .caseInsensitive) {
            let name = String(raw[..<sep.lowerBound].dropFirst(4)).trimmingCharacters(in: .whitespaces)
            let value = String(raw[sep.upperBound...])
            let sensitive: Set<String> = [
                "password", "passcode", "secret", "pin", "token", "credential", "cvv", "otp", "key",
            ]
            guard name.count >= 2, name.count <= 90, !value.isEmpty, value.count <= 300,
                !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                !raw.contains(where: \.isNewline),
                sensitive.isDisjoint(with: Request.normalize(name).split(separator: " ").map(String.init))
            else {
                self = .invalid
                return
            }
            self = .replace(label: name, value: value)
            return
        }
        if lower.hasPrefix("set "), lower.contains(" field to") {
            self = .invalid
            return
        }
        let q = Request.normalize(raw)
        if ["list controls", "show controls"].contains(q) {
            self = .list
            return
        }
        if ["what changed", "show changes"].contains(q) {
            self = .changes
            return
        }
        for prefix in ["click control ", "point at control ", "show control "] where lower.hasPrefix(prefix) {
            let number = raw.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            guard let id = Int(number), (1...650).contains(id) else {
                self = .invalid
                return
            }
            self = prefix.hasPrefix("click") ? .activate(id) : .point(id)
            return
        }
        return nil
    }
}

/// Names, roles, geometry and switch states only. No field contents.
public struct ControlDelta {
    public let added, removed, changed: [Candidate]
    public init(old: [Candidate], new: [Candidate]) {
        // Match by name and role. Never use this comparison to authorize an action.
        var pool = old
        var additions = [Candidate]()
        var changes = [Candidate]()
        for item in new {
            let i =
                pool.firstIndex(of: item) ?? pool.firstIndex { $0.label == item.label && $0.role == item.role }
            guard let i else {
                additions.append(item)
                continue
            }
            if pool.remove(at: i).state != item.state { changes.append(item) }
        }
        added = additions
        removed = pool
        changed = changes
    }
    public var summary: String {
        var lines = changed.map { c in "\(c.label) " + (c.state.map { $0 ? "on" : "off" } ?? "changed") }
        lines += added.map { "Added \($0.label)" }
        lines += removed.map { "Removed \($0.label)" }
        if lines.isEmpty { return "No control or switch changes detected." }
        return lines.prefix(4).joined(separator: " · ") + (lines.count > 4 ? " · +\(lines.count-4) more" : "")
    }
}

public struct StepTimes {
    public enum Stage: String, CaseIterable {
        case controls, frame, reply, dispatch, verified
    }
    public private(set) var offsets: [Stage: Double] = [:]
    public private(set) var verifications = 0
    public private(set) var reviewMS = 0.0
    private let start: TimeInterval
    public init(now: TimeInterval = ProcessInfo.processInfo.systemUptime) { start = now }
    public mutating func mark(_ stage: Stage, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if stage == .verified { verifications += 1 }
        if offsets[stage] == nil { offsets[stage] = max(0, now - start) * 1000 }
    }
    public mutating func reviewed(since: TimeInterval, now: TimeInterval = ProcessInfo.processInfo.systemUptime)
    {
        reviewMS += max(0, now - since) * 1000
    }
    public var summary: String {
        var labels = Stage.allCases.compactMap { stage in
            offsets[stage].map { "\(stage.rawValue) \(Int($0.rounded()))" }
        }
        if reviewMS > 0 { labels.append("review \(Int(reviewMS.rounded()))") }
        return labels.isEmpty ? "" : labels.joined(separator: " · ") + " ms"
    }
}
