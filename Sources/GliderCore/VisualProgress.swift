import Foundation

public struct SurfaceGesture: Equatable, Sendable {
    public let addresses: [[Int]]
    public let start: CGPoint
    public let end: CGPoint?
    public let description: String
    public let risky: Bool
    public init(
        _ step: VisualDecision, surface: VisualSurface, window: CGRect, bottom: BoardBottom? = nil
    ) throws {
        guard step.action == .drag || step.action == .click else { throw VisualProblem.invalid }
        let from: [Int]
        let to: [Int]?
        if let bottom {
            guard surface.columns == 8, surface.rows == 8, step.from == nil, step.to == nil,
                let source = step.source
            else { throw VisualProblem.invalid }
            from = try bottom.address(source)
            to = try step.destination.map(bottom.address)
            description =
                step.action.rawValue + " " + source + (step.destination.map { " → " + $0 } ?? "")
        } else {
            guard let start = step.from, step.source == nil, step.destination == nil else {
                throw VisualProblem.invalid
            }
            from = start
            to = step.to
            description = step.action.rawValue + " \(from)" + (to.map { " → \($0)" } ?? "")
        }
        guard (step.action == .drag) == (to != nil) else { throw VisualProblem.invalid }
        addresses = [from] + (to.map { [$0] } ?? [])
        start = try surface.point(from, in: window)
        end = try to.map { try surface.point($0, in: window) }
        if let end, hypot(end.x - start.x, end.y - start.y) < 4 { throw VisualProblem.invalid }
        risky = step.risky ?? true
    }
}

/// One outstanding input. Motion alone never acknowledges it. Model feedback alone cannot do so either.
public struct VisualProgress: Sendable {
    public static let requestLimit = 160
    public static let duration: TimeInterval = 1200
    public private(set) var requests = 0
    public private(set) var accepted = 0
    public private(set) var pending: SurfaceGesture?
    public private(set) var history: [String] = []
    public private(set) var rejected = 0
    private var last: String?
    private let started: TimeInterval
    public init(now: TimeInterval = ProcessInfo.processInfo.systemUptime) { started = now }

    public func check(now: TimeInterval = ProcessInfo.processInfo.systemUptime) throws {
        guard now >= started, now - started < Self.duration else { throw VisualProblem.exhausted }
    }
    public mutating func beginRequest(now: TimeInterval = ProcessInfo.processInfo.systemUptime) throws {
        try check(now: now)
        guard requests < Self.requestLimit else { throw VisualProblem.exhausted }
        requests += 1
    }
    public mutating func dispatch(_ gesture: SurfaceGesture) throws {
        guard pending == nil else { throw VisualProblem.uncertain }
        guard last != gesture.description else { throw VisualProblem.repeated }
        pending = gesture
        last = gesture.description
    }
    public mutating func reconcile(_ step: VisualDecision, changed: Bool) throws {
        guard let pending else {
            guard step.effect == .none else { throw VisualProblem.invalid }
            return
        }
        switch step.effect {
        case .applied where changed:
            accepted += 1
            rejected = 0
        case .rejected where !changed && step.action != .done:
            rejected += 1
            guard rejected <= 2 else { throw VisualProblem.repeated }
        default: throw VisualProblem.uncertain
        }
        history.append("\(pending.description) · \(step.effect.rawValue) · \(step.summary.prefix(150))")
        if history.count > 12 { history.removeFirst() }
        self.pending = nil
    }
}
