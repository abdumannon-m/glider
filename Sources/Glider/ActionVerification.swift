import AppKit
import GliderCore

extension Agent {
    /// Re-observe the same target with a bounded backoff. The probe must never issue input.
    func verify(_ token: UInt64, within seconds: Double, _ probe: () async throws -> Bool) async throws -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        var delay = 25
        repeat {
            try check(token)
            let matched = try await probe()
            try check(token)
            if matched { return true }
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 { break }
            try await Task.sleep(for: .milliseconds(min(delay, Int(left * 1000) + 1)))
            delay = min(delay * 2, 160)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return false
    }

    func waitForControl(_ request: ControlWait, in focus: Focus?, _ token: UInt64) async throws -> String {
        try await timed(request.appearing ? "Wait for control" : "Wait for removal", token, verify: true) {
            try await performWaitForControl(request, in: focus, token)
        }
    }

    private func performWaitForControl(_ request: ControlWait, in focus: Focus?, _ token: UInt64) async throws -> String {
        guard let focus, focus.window != nil, permissions.control || fixturePID != nil else {
            throw CaptureError.failed("Focus a window and allow Accessibility to watch its controls.")
        }
        guard privateModeBundleID.isEmpty || privateModeBundleID == focus.bundle else {
            throw CaptureError.failed("The focused window is outside Private mode.")
        }
        if executionMode == .dryRun { return "Dry run: would wait for “\(request.label)”." }
        var condition = request
        let description = "“\(request.label)” to " + (request.appearing ? "appear" : "disappear")
        said = "Waiting for \(description)…"
        recorder.recordRoute("wait_control", detail: SessionRedactor.sanitize(description))
        let confirmed = try await verify(token, within: 8) {
            guard focus.valid() else { throw CancellationError() }
            let index = await Task.detached { ControlIndex.scan(focus) }.value
            guard focus.valid() else { throw CancellationError() }
            return condition.observe(labels: index.items.map(\.label), complete: index.complete)
        }
        guard confirmed else { throw CaptureError.failed("Timed out waiting for \(description). Stopped.") }
        completed += 1
        times.mark(.verified)
        return "Verified “\(request.label)” " + (request.appearing ? "appeared." : "disappeared.")
    }
}
