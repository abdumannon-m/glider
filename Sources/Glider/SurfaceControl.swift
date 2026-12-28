import AppKit
import GliderCore

struct VisualStatus {
    let label: String
    let requests: Int
    let accepted: Int
    let cost: Double?
}

@MainActor final class SurfaceControl: VisualDriver {
    unowned let agent: Agent
    let config: RouterConfig
    let focus: Focus
    let token: UInt64
    let privateBundle: String
    let careful: Bool
    let window: CGRect
    let feed: WindowFeed

    init(agent: Agent, config: RouterConfig, focus: Focus, window: CGRect, token: UInt64, feed: WindowFeed) {
        self.feed = feed
        self.agent = agent
        self.config = config
        self.focus = focus
        self.window = window
        self.token = token
        privateBundle = agent.privateModeBundleID
        careful = agent.strictConfirmations
    }

    func validate() throws {
        try agent.check(token)
        guard agent.mode == .budget, agent.executionMode == .drive, agent.permissions.control,
            agent.permissions.screen, agent.privateModeBundleID == privateBundle,
            privateBundle.isEmpty || privateBundle == focus.bundle, agent.strictConfirmations == careful,
            focus.valid()
        else { throw CancellationError() }
    }

    func capture(fresh: Bool) async throws -> Frame {
        try validate()
        let frame = try await feed.capture(fresh: fresh)
        try validate()
        guard frame.display == focus.display else { throw CancellationError() }
        return frame
    }

    func decide(_ state: VisualCheckpoint, frame: Frame) async throws -> ModelReply {
        try validate()
        agent.phase = .thinking
        agent.times.mark(.frame)
        // The stream keeps running while the provider reasons. Surface changes are coalesced
        // into one fresh observation, never a queue of stale requests.
        let watcher = Task { @MainActor [weak self] in
            var baseline: [UInt8]?
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                let current = try await self.capture(fresh: false)
                let pixels = try current.stamp(state.surface)
                if let baseline, FrameGate.differs(baseline, pixels, pixelThreshold: 15, fraction: 0.0015) {
                    self.publish(state, label: "Position changing")
                    return
                }
                baseline = pixels
            }
        }
        defer { watcher.cancel() }
        let reply = try await agent.timed(state.surface == nil ? "Locate surface" : "Analyze position", token) {
            try await Router.inspectSurface(config, state, frame)
        }
        agent.bill(reply.dollars)
        agent.times.mark(.reply)
        try validate()
        return reply
    }

    func lock(_ surface: VisualSurface, frame: Frame) async throws {
        try validate()
        let rect = surface.bounds(in: frame.windowRect)
        guard rect.width >= 60, rect.height >= 60, window.insetBy(dx: -3, dy: -3).contains(rect),
            rect.width >= CGFloat(surface.columns * 6), rect.height >= CGFloat(surface.rows * 6)
        else {
            throw VisualProblem.invalid
        }
        agent.overlay.guideAnnotate(rect: rect, style: .box, label: "Task area")
        let shape = surface.columns == 0 ? "canvas" : "\(surface.columns) × \(surface.rows) grid"
        try await agent.review(
            "Allow clicks and drags inside this \(shape) in \(focus.bundle)? Check the highlighted area.", token)
        try validate()
        agent.phase = .thinking
    }

    private func label(at point: CGPoint) throws -> String {
        guard window.contains(point), let node = focus.hit(point),
            AX.text(node, "AXSubrole") != "AXSecureTextField", AX.text(node, "AXRole") != "AXSecureTextField",
            AX.bool(node, "AXEnabled") != false
        else { throw VisualProblem.moved }
        return AX.title(node)
    }

    func authorize(_ gesture: SurfaceGesture, summary: String) async throws {
        try validate()
        var review = careful || gesture.risky
        for point in [gesture.start, gesture.end].compactMap({ $0 }) {
            let name = try label(at: point)
            let call = ParsedCall(
                action: .click(x: 0, y: 0, button: .left, count: 1),
                modelSaysRisky: gesture.risky, intent: summary)
            if case .ask = SafetyPolicy().check(
                call, frontmostBundleID: focus.bundle,
                target: name.isEmpty ? "Approved surface" : name)
            {
                review = true
            }
        }
        if review {
            agent.overlay.pointAt(gesture.end ?? gesture.start, label: gesture.description)
            try await agent.review("\(focus.bundle) · \(gesture.description) · \(summary.prefix(90))", token)
        }
        try validate()
    }

    func execute(_ gesture: SurfaceGesture) async throws {
        try validate()
        _ = try label(at: gesture.start)
        if let end = gesture.end { _ = try label(at: end) }
        agent.phase = .acting
        defer { if (try? agent.check(token)) != nil { agent.phase = .thinking } }
        try await agent.timed(gesture.end == nil ? "Select on surface" : "Drag on surface", token) {
            agent.times.mark(.dispatch)
            let valid = { (try? self.validate()) != nil }
            if let end = gesture.end {
                try await agent.hands.drag(from: gesture.start, to: end, valid: valid)
            } else {
                try await agent.hands.click(at: gesture.start, button: .left, count: 1, valid: valid)
            }
        }
    }

    func publish(_ state: VisualCheckpoint, label: String) {
        guard (try? agent.check(token)) != nil else { return }
        agent.visualStatus = VisualStatus(
            label: label, requests: state.progress.requests,
            accepted: state.progress.accepted, cost: state.dollars)
        agent.said = String(state.summary.prefix(115))
    }

    func confirmed() {
        // Visual evidence plus model interpretation is weaker than a native state read.
        agent.completed += 1
    }
}

extension Agent {
    func pursue(_ goal: VisualGoal, focus initial: Focus?, token: UInt64, saved: VisualCheckpoint?) async throws
        -> String
    {
        guard executionMode == .drive else {
            throw CaptureError.failed("Visual tasks need Drive mode. No input sent.")
        }
        guard mode == .budget, let config = activeRouterConfig() else {
            throw CaptureError.failed(
                "Choose Smart and a vision-capable detail model in Settings to run visual tasks.")
        }
        guard permissions.control, permissions.screen else {
            throw CaptureError.failed("Visual tasks need Accessibility and Screen Recording.")
        }
        let scope = AISession.scope([
            config.provider.rawValue, config.effectiveBaseURL, config.effectiveDetailModel, config.apiKey,
        ])
        if let saved {
            try saved.progress.check()
            guard saved.scope == scope, saved.goal == goal else { throw CancellationError() }
        }
        excludeFromSession = true
        let title = initial.flatMap { AX.windowTitle(pid: $0.pid) }?.lowercased() ?? ""
        let inChessBrowser = Self.isBrowser(initial) && title.contains("chess")
        let useChessApp =
            saved == nil && goal.chess && !goal.onScreen && initial?.bundle != "com.apple.Chess"
            && !inChessBrowser
        let target = useChessApp ? "Apple Chess" : initial?.bundle ?? "the focused window"
        guard
            privateModeBundleID.isEmpty
                || privateModeBundleID == (useChessApp ? "com.apple.Chess" : initial?.bundle)
        else { throw CaptureError.failed("This visual task is outside Private mode.") }
        try await review(
            "Analyze \(target) with \(config.effectiveDetailModel)? Sends window images for up to 20 min or 160 requests. API costs may apply.",
            token)
        try check(token)
        guard initial?.valid() != false, executionMode == .drive else { throw CancellationError() }
        phase = .thinking
        if useChessApp {
            _ = try await natural(.openApp("Chess"), initial, token)
            guard
                try await verify(
                    token, within: 3, { Focus()?.bundle == "com.apple.Chess" && Focus()?.window != nil })
            else { throw CaptureError.failed("Open a practice game in Chess, then say “play chess here”.") }
            try await Task.sleep(for: .milliseconds(400))
        }
        try check(token)
        guard let focus = useChessApp ? Focus() : initial, let bounds = focus.bounds, focus.window != nil,
            !useChessApp || focus.bundle == "com.apple.Chess", focus.displayBounds.contains(bounds)
        else { throw CaptureError.failed("Keep the entire task window visible on one display.") }
        capturer.stop()
        let feed = try await WindowFeed(pid: focus.pid, bounds: bounds, display: focus.display)
        defer { feed.stop() }
        let driver = SurfaceControl(
            agent: self, config: config, focus: focus, window: bounds, token: token, feed: feed)
        let checkpoint: VisualCheckpoint
        if let saved {
            checkpoint = saved
        } else {
            let first = try await driver.capture(fresh: false)
            checkpoint = VisualCheckpoint(goal: goal, scope: scope, mapping: first.mapping)
        }
        let run = VisualRun(state: checkpoint, driver: driver)
        bindVisualRun(run, focus: focus)
        let result = try await run.run()
        try check(token)
        return "Model result · \(result)"
    }
}
