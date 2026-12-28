import AppKit
import GliderCore

extension Agent {
    /// Only a known non-dispatch or a read-only operation can enter an alternative route.
    func recover<T>(_ label: String, token: UInt64, _ operation: () async throws -> T) async throws -> T {
        try check(token)
        guard recoveryAttempts < 2 else {
            throw CaptureError.failed("Recovery limit reached. Check the last step.")
        }
        recoveryAttempts += 1
        recoveryLabel = label
        defer { if (try? check(token)) != nil { recoveryLabel = nil } }
        recorder.recordRoute("recovery", detail: label)
        return try await timed(label, token, operation)
    }

    func captureForObservation(fresh: Bool = false, token: UInt64) async throws -> Frame {
        try check(token)
        do { return try await capturer.capture(fresh: fresh) }
        catch is CancellationError { throw CancellationError() }
        catch CaptureError.noPermission { throw CaptureError.noPermission }
        catch CaptureError.noDisplay { throw CaptureError.noDisplay }
        catch {
            return try await recover("Refresh screen capture", token: token) {
                try await Task.sleep(for: .milliseconds(95))
                try check(token)
                return try await capturer.capture(fresh: true)
            }
        }
    }

    func recoveredSwitch(_ control: Control, desired: Bool, focus: Focus, token: UInt64) async throws -> AXError {
        try await recover("Set switch directly", token: token) {
            let index = try await windowIndex.read(focus, force: true)
            try check(token)
            let matches = index.controls.filter {
                $0.item.role == .toggle && Request.normalize($0.item.label) == Request.normalize(control.item.label)
            }
            var writable = DarwinBoolean(false)
            guard index.complete, matches.count == 1, let candidate = matches.first,
                  CFEqual(candidate.node, control.node), CFEqual(candidate.labelNode, control.labelNode),
                  candidate.item == control.item, candidate.item.state == !desired,
                  AXUIElementIsAttributeSettable(control.node, "AXValue" as CFString, &writable) == .success,
                  writable.boolValue, control.valid(in: focus) else {
                throw CaptureError.failed("Cannot set this switch safely. Stopped.")
            }
            return AXUIElementSetAttributeValue(control.node, "AXValue" as CFString, NSNumber(value: desired))
        }
    }
}
