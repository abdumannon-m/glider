import AppKit
import GliderCore

extension Frame {
    var windowRect: CGRect {
        CGRect(
            x: mapping.displayX, y: mapping.displayY, width: mapping.displayWidth,
            height: mapping.displayHeight)
    }
    func detail(_ surface: VisualSurface?) throws -> Frame {
        guard let surface else { return self }
        return try crop(surface.bounds(in: windowRect))
    }
    func stamp(_ surface: VisualSurface?) throws -> [UInt8] {
        ScreenCapturer.signature(try detail(surface).image, w: 192, h: 108)
    }
}

struct VisualCheckpoint {
    let goal: VisualGoal
    let scope: String
    let mapping: ScreenMapping
    var surface: VisualSurface?
    var bottom: BoardBottom?
    var previous: Data?
    var priorStamp: [UInt8] = []
    var changedCells: [[Int]] = []
    var progress = VisualProgress()
    var observation = "Initial observation"
    var summary = ""
    var dollars: Double? = 0
}

/// Same driver boundary for native input and the no-input replay harness.
@MainActor protocol VisualDriver: AnyObject {
    func validate() throws
    func capture(fresh: Bool) async throws -> Frame
    func decide(_ state: VisualCheckpoint, frame: Frame) async throws -> ModelReply
    func lock(_ surface: VisualSurface, frame: Frame) async throws
    func authorize(_ gesture: SurfaceGesture, summary: String) async throws
    func execute(_ gesture: SurfaceGesture) async throws
    func publish(_ state: VisualCheckpoint, label: String)
    func confirmed()
}

@MainActor final class VisualRun {
    private let driver: any VisualDriver
    private(set) var state: VisualCheckpoint
    private var stale = 0
    private var parseFailures = 0
    private var idle = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(state: VisualCheckpoint, driver: any VisualDriver) {
        self.state = state
        self.driver = driver
    }
    private func check() throws {
        try Task.checkCancellation()
        try driver.validate()
        try state.progress.check()
    }
    private func capture(_ fresh: Bool) async throws -> Frame {
        try check()
        let frame = try await driver.capture(fresh: fresh)
        try check()
        guard frame.mapping == state.mapping else { throw VisualProblem.moved }
        return frame
    }

    private func differs(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        FrameGate.differs(a, b, pixelThreshold: 15, fraction: 0.0015)
    }

    /// Inspect the local stream at higher frequency immediately after input. Only stable changes
    /// wake the model. During long waits, compare a fresh snapshot periodically to catch a stalled stream.
    private func observe(after baseline: [UInt8], waiting: Bool) async throws -> Frame {
        let start = now
        let limit = waiting ? 60.0 : 3.5
        var stream: [UInt8]?
        var needsCheck = true
        var nextFresh = start + 1
        driver.publish(state, label: waiting ? "Waiting for a change" : "Checking result")
        while now - start < limit {
            try await Task.sleep(for: .milliseconds(now - start < 1.2 ? 85 : 240))
            let sample = try await capture(false).stamp(state.surface)
            let moving = stream.map { differs($0, sample) } ?? true
            stream = sample
            if moving { needsCheck = true }
            guard (!moving && needsCheck) || now >= nextFresh else { continue }
            needsCheck = false
            nextFresh = now + 2
            // Stream surfaces and snapshots can use different color transforms and scaling.
            // Compare each source only to itself, including at the final stability check.
            let first = try await capture(true).stamp(state.surface)
            guard differs(baseline, first) else { continue }
            try await Task.sleep(for: .milliseconds(110))
            let frame = try await capture(true)
            let second = try frame.stamp(state.surface)
            if differs(first, second) || !differs(baseline, second) {
                needsCheck = true
                continue
            }
            state.observation =
                waiting
                ? "Surface changed while waiting. Check whose turn it is." : "Stable change after input."
            idle = 0
            return frame
        }
        // No movement is also evidence. Allow the model to distinguish rejection from uncertainty.
        let last = try await capture(true).stamp(state.surface)
        try await Task.sleep(for: .milliseconds(110))
        let frame = try await capture(true)
        guard !differs(last, try frame.stamp(state.surface)) else { throw VisualProblem.stagnant }
        if waiting {
            idle += 1
            guard idle <= 2 else { throw VisualProblem.stagnant }
        }
        state.observation =
            "No clear transition. Check for a missed selection, pending reply or end condition."
        return frame
    }

    private func previousImage(_ frame: Frame) throws -> Data {
        guard let image = try frame.detail(state.surface).scaled(maxSide: 640).jpeg(quality: 0.78)
        else { throw VisualProblem.invalid }
        return image
    }

    func run() async throws -> String {
        var frame = try await capture(true)
        if let surface = state.surface {
            try await driver.lock(surface, frame: frame)
            state.observation = "Resumed. Re-read the current position before any new input."
        }
        while true {
            try check()
            try state.progress.beginRequest()
            let baseline = try frame.stamp(state.surface)
            state.changedCells =
                state.surface?.changedCells(
                    previous: state.priorStamp, current: baseline,
                    width: 192, height: 108) ?? []
            driver.publish(state, label: state.surface == nil ? "Finding surface" : "Reading position")
            let reply = try await driver.decide(state, frame: frame)
            try check()
            if let cost = reply.dollars, let total = state.dollars {
                state.dollars = total + cost
            } else {
                state.dollars = nil
            }
            guard reply.calls.isEmpty else { throw VisualProblem.invalid }
            let step: VisualDecision
            do { step = try VisualDecision.parse(reply.text) } catch {
                guard parseFailures < 1 else { throw error }
                parseFailures += 1
                state.observation =
                    "Invalid reply. Return exactly one JSON object. No input was sent for that reply."
                frame = try await capture(true)
                continue
            }
            if step.action == .stop { throw CaptureError.failed("Visual task stopped. " + step.summary) }
            if step.action == .locate {
                guard state.surface == nil, let surface = step.surface, step.effect == .none,
                    !state.goal.chess || (surface.columns == 8 && surface.rows == 8)
                else { throw VisualProblem.invalid }
                state.surface = surface
                state.bottom = state.goal.chess ? step.bottom : nil
                try await driver.lock(surface, frame: frame)
                frame = try await capture(true)
                state.observation = "Surface locked. Check orientation and current turn."
                continue
            }
            guard let surface = state.surface, step.surface == nil,
                step.bottom == nil || step.bottom == state.bottom
            else { throw VisualProblem.invalid }
            let current = try await capture(true)
            // A reply can be stale even if it says the task is complete.
            if differs(baseline, try current.stamp(surface)) {
                stale += 1
                guard stale <= 4 else { throw VisualProblem.moved }
                driver.publish(state, label: "Refreshing position")
                frame = try await observe(after: baseline, waiting: false)
                continue
            }
            stale = 0
            let prior = state.progress.accepted
            if let pending = state.progress.pending, step.effect == .applied,
                surface.columns > 0, surface.columns <= 24, surface.rows <= 24,
                !pending.addresses.allSatisfy(state.changedCells.contains)
            {
                throw VisualProblem.uncertain
            }
            try state.progress.reconcile(step, changed: differs(state.priorStamp, baseline))
            if state.progress.accepted > prior { driver.confirmed() }
            state.summary = step.summary
            if step.action == .done { return step.summary }
            if step.action == .wait {
                state.previous = try previousImage(frame)
                state.priorStamp = baseline
                frame = try await observe(after: baseline, waiting: true)
                continue
            }
            let gesture = try SurfaceGesture(
                step, surface: surface, window: frame.windowRect, bottom: state.bottom)
            try await driver.authorize(gesture, summary: step.summary)
            let fresh = try await capture(true)
            guard !differs(baseline, try fresh.stamp(surface)) else { throw VisualProblem.moved }
            for point in [gesture.start, gesture.end].compactMap({ $0 }) {
                guard
                    !FrameGate.differs(
                        frame.fingerprint(around: point), fresh.fingerprint(around: point),
                        pixelThreshold: 16, fraction: 0.02)
                else { throw VisualProblem.moved }
            }
            state.previous = try previousImage(frame)
            state.priorStamp = baseline
            try state.progress.dispatch(gesture)
            try check()
            try await driver.execute(gesture)
            try check()
            frame = try await observe(after: baseline, waiting: false)
        }
    }
}
