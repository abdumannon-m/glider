import AppKit
import GliderCore

extension Frame {
    func motionSample(at point: CGPoint?) -> ScreenMotion.Sample {
        let pixels = ScreenCapturer.signature(image, w: ScreenMotion.Sample.width, h: ScreenMotion.Sample.height)
        return .init(pixels: pixels, target: point.map { fingerprint(around: $0) })
    }
}

extension Agent {
    /// Use the warm stream during transitions. Confirm the last observation with an independent snapshot.
    func observeTransition(from frame: Frame, at point: CGPoint?, focus: Focus?, fullScreen: Bool,
                           batchedStep: Bool, token: UInt64) async throws -> String {
        try await timed("Watch screen", token) {
            var motion = ScreenMotion(frame.motionSample(at: point))
            var confirm = false
            visualState = .waiting
            defer { if (try? check(token)) != nil { visualState = nil } }
            let end = ProcessInfo.processInfo.systemUptime + 2.5
            for i in 0..<22 {
                if ProcessInfo.processInfo.systemUptime >= end { break }
                try await Task.sleep(for: .milliseconds(i < 4 ? 52 : 115))
                try check(token)
                if let focus, !focus.valid() {
                    guard !strictConfirmations, !batchedStep else {
                        throw CaptureError.failed("Window changed. Stopped before the next action.")
                    }
                    return "Window changed."
                }
                let fresh = confirm || i == 5 || i == 12
                let captured = try await captureForObservation(fresh: fresh, token: token)
                try check(token)
                let after = fullScreen ? captured : try captured.crop(focus?.bounds)
                guard frame.display == after.display, frame.mapping == after.mapping else { throw CancellationError() }
                let loading = Self.isBrowser(focus) && (fresh || visualState == .loading)
                    && focus.map { PageReader(pid: $0.pid)?.isLoaded == false } == true
                let state = motion.observe(after.motionSample(at: point), loading: loading)
                if visualState != state { visualState = state }
                if state == .settled && fresh {
                    guard focus?.valid() != false else { throw CancellationError() }
                    return "Screen settled."
                }
                confirm = state == .settled
            }
            let why = visualState == .waiting ? "No lasting change detected." : "The screen is still changing."
            throw CaptureError.failed(why + " Stopped without repeating the action.")
        }
    }
}
