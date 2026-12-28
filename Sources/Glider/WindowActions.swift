import AppKit
import GliderCore

/// One explicit listing remains valid only in that window and for those exact elements.
struct WindowListing {
    let focus: Focus
    let controls: [Control]
    let created = ProcessInfo.processInfo.systemUptime
    func resolve(_ number: Int, current: ControlIndex) -> Control? {
        guard ProcessInfo.processInfo.systemUptime - created < 60, focus.valid(),
            current.complete, controls.indices.contains(number - 1)
        else { return nil }
        let original = controls[number - 1]
        let found = current.controls.filter {
            $0.id == original.id && CFEqual($0.node, original.node) && CFEqual($0.labelNode, original.labelNode)
                && $0.item == original.item
        }
        return found.count == 1 ? found[0] : nil
    }
    var lines: [String] {
        controls.enumerated().map { i, c in
            let suffix = c.item.state.map { $0 ? " · on" : " · off" } ?? ""
            return "\(i+1)   \(c.item.label)   ·   \(c.item.role.rawValue)\(suffix)"
        }
    }
}

extension Control {
    /// Never read a secure field or retain the contents in an index or activity log.
    func editableText(in focus: Focus) -> String? {
        guard item.role == .field, valid(in: focus), AX.text(node, "AXRole") == "AXTextField",
            AX.text(node, "AXSubrole") != "AXSecureTextField"
        else { return nil }
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(node, "AXValue" as CFString, &writable) == .success,
            writable.boolValue
        else { return nil }
        return AX.text(node, "AXValue")
    }
    func replace(_ value: String, ifUnchanged old: String, in focus: Focus) -> Bool {
        guard !Task.isCancelled, editableText(in: focus) == old else { return false }
        return AXUIElementSetAttributeValue(node, "AXValue" as CFString, value as CFString) == .success
    }
}

extension Agent {
    func windowAction(_ command: WindowCommand, _ focus: Focus, _ token: UInt64) async throws -> String {
        try await timed("Window control", token, verify: true) {
            try await performWindowAction(command, focus, token)
        }
    }

    private func performWindowAction(_ command: WindowCommand, _ focus: Focus, _ token: UInt64) async throws -> String {
        guard permissions.control else { return "Allow Accessibility for local controls." }
        guard command != .invalid else {
            return "Use a listed control number or a short, non-sensitive field value."
        }
        guard focus.window != nil else { return "Focus a window first." }
        let index = try await windowIndex.read(focus, force: command == .list || command == .changes)
        try check(token)
        times.mark(.controls)
        guard focus.valid(), index.complete else {
            clearListing()
            return "Couldn’t read the entire window. Try a smaller view."
        }
        switch command {
        case .list, .changes:
            fileResults = nil
            let previous = listing
            let snapshot = WindowListing(focus: focus, controls: index.controls)
            listing = snapshot
            listedControls = snapshot.lines
            if command == .changes, let previous, previous.focus.valid() {
                return ControlDelta(old: previous.controls.map(\.item), new: index.items).summary
            }
            if snapshot.controls.isEmpty { return "No named controls found." }
            return "\(snapshot.controls.count) controls. Try “Point at control 2” or “Click control 2”."
        case .point(let n), .activate(let n):
            guard let control = listing?.resolve(n, current: index) else {
                clearListing()
                return "That control changed or expired. Say “List controls” again."
            }
            listedControls = []
            let point = command == .point(n)
            guard let request = Request((point ? "point at " : "click ") + "control \(n)") else {
                throw CancellationError()
            }
            return try await native(control, request, focus, token, suggested: true)
        case .replace(let label, let value):
            listedControls = []
            let matches = index.controls.filter {
                $0.item.role == .field && $0.item.label.caseInsensitiveCompare(label) == .orderedSame
            }
            guard matches.count == 1, let field = matches.first, let old = field.editableText(in: focus) else {
                return "I need one visible, editable, non-secure field with that exact name."
            }
            if old == value {
                completed += 1
                times.mark(.verified)
                return "The field already matches."
            }
            try await review("\(focus.bundle) · Replace “\(field.item.label)” with “\(value)”?", token)
            try check(token)
            let updated = try await windowIndex.read(focus, force: true)
            try check(token)
            let again = updated.controls.filter {
                $0.item.role == .field && $0.item.label.caseInsensitiveCompare(label) == .orderedSame
            }
            guard updated.complete, again.count == 1, CFEqual(again[0].node, field.node),
                field.editableText(in: focus) == old
            else { return "Field changed during review. Nothing written." }
            phase = .acting
            times.mark(.dispatch)
            guard field.replace(value, ifUnchanged: old, in: focus) else {
                throw CaptureError.failed("Couldn’t confirm the write. Stopped without retrying.")
            }
            for delay in [0, 15, 45, 100, 200] {
                if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
                try check(token)
                if field.editableText(in: focus) == value {
                    completed += 1
                    times.mark(.verified)
                    overlay.feedback(field.item.center)
                    return "Verified \(field.item.label)."
                }
            }
            throw CaptureError.failed("Field result unverified. Stopped without retrying.")
        case .invalid: return "Unsupported command."
        }
    }
}
