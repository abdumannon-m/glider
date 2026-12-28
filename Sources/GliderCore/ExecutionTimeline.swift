import Foundation

/// Durations use a monotonic clock. Labels are action categories, never speech or field values.
public struct ExecutionTimeline: Sendable {
    public enum Outcome: String, Sendable {
        case running, finished, verified, interrupted, cancelled, failed
    }

    public struct Entry: Identifiable, Sendable {
        public let id: UUID
        public let label: String
        public let started: TimeInterval
        public fileprivate(set) var ended: TimeInterval?
        public fileprivate(set) var outcome: Outcome
        public func milliseconds(at now: TimeInterval) -> Double {
            max(0, (ended ?? now) - started) * 1000
        }
    }

    public private(set) var entries: [Entry] = []
    public init() {}

    @discardableResult
    public mutating func start(_ label: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> UUID {
        let id = UUID()
        entries.append(Entry(id: id, label: label, started: now, outcome: .running))
        if entries.count > 60, let i = entries.firstIndex(where: { $0.ended != nil }) { entries.remove(at: i) }
        return id
    }

    public mutating func end(_ id: UUID, _ outcome: Outcome, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].ended == nil else { return }
        entries[i].ended = now
        entries[i].outcome = outcome
    }

    public mutating func closeRunning(_ outcome: Outcome, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        for entry in entries where entry.ended == nil { end(entry.id, outcome, now: now) }
    }

    public mutating func clearFinished() { entries.removeAll { $0.ended != nil } }
}
