import AppKit
import ApplicationServices
import CoreGraphics
import GliderCore

/// Posts mouse and keyboard events. Every event carries a marker so Glider can tell
/// its own input apart from the person's (the person's input pauses Glider).
final class InputExecutor {
    static let marker: Int64 = 0x474C_4944  // "GLID"

    static var hasPermission: Bool { AXIsProcessTrusted() }
    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private let source = CGEventSource(stateID: .combinedSessionState)

    private func post(_ event: CGEvent?) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }

    func move(to p: CGPoint) {
        post(
            CGEvent(
                mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left))
    }

    @MainActor func click(at p: CGPoint, button: AgentAction.MouseButton, count: Int, valid: () -> Bool)
        async throws
    {
        guard valid() else { throw CancellationError() }
        move(to: p)
        try await Task.sleep(for: .milliseconds(8))
        let (down, up, cgButton): (CGEventType, CGEventType, CGMouseButton) =
            button == .right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        for n in 1...count {
            let d = CGEvent(
                mouseEventSource: source, mouseType: down, mouseCursorPosition: p, mouseButton: cgButton)
            let u = CGEvent(
                mouseEventSource: source, mouseType: up, mouseCursorPosition: p, mouseButton: cgButton)
            d?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
            u?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
            guard valid(), let d, let u else { throw CancellationError() }
            post(d)
            try? await Task.sleep(for: .milliseconds(12))
            post(u)  // Always release a held button, even on cancellation.
            try Task.checkCancellation()
            if n < count { try await Task.sleep(for: .milliseconds(45)) }
        }
    }

    /// Move along a smooth path. A held button is released even if focus or task ownership changes.
    @MainActor func drag(from start: CGPoint, to end: CGPoint, valid: () -> Bool) async throws {
        try Task.checkCancellation()
        guard valid() else { throw CancellationError() }
        move(to: start)
        try await Task.sleep(for: .milliseconds(35))
        func event(_ type: CGEventType, _ position: CGPoint) throws -> CGEvent {
            guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: position,
                                  mouseButton: .left) else { throw CaptureError.failed("Mouse input unavailable.") }
            e.setIntegerValueField(.mouseEventClickState, value: 1)
            return e
        }
        let down = try event(.leftMouseDown, start)
        let up = try event(.leftMouseUp, start)
        guard valid() else { throw CancellationError() }
        post(down)
        var position = start
        defer {
            up.location = position
            post(up)
        }
        let steps = min(28, max(12, Int(hypot(end.x-start.x, end.y-start.y) / 22)))
        try await Task.sleep(for: .milliseconds(55))
        for i in 1...steps {
            try Task.checkCancellation()
            guard valid() else { throw CancellationError() }
            let t = CGFloat(i) / CGFloat(steps)
            let f = t*t*(3-2*t)
            let next = CGPoint(x: start.x + (end.x-start.x)*f, y: start.y + (end.y-start.y)*f)
            post(try event(.leftMouseDragged, next))
            position = next
            try await Task.sleep(for: .milliseconds(12))
        }
        try await Task.sleep(for: .milliseconds(40))
    }

    func scroll(at p: CGPoint, dx: Int, dy: Int) {
        move(to: p)

        // Wheel 1 is vertical (positive = content moves down = "scroll up"), wheel 2 horizontal.
        post(
            CGEvent(
                scrollWheelEvent2Source: source, units: .line, wheelCount: 2,
                wheel1: Int32(-dy), wheel2: Int32(-dx), wheel3: 0))
    }

    @MainActor func type(_ text: String, shiftReturnForNewline: Bool = false, valid: () -> Bool) async throws {
        // Send 1 character (or 1 surrogate pair) per keyDown/keyUp with clean flags so AppKit,
        // WebKit (Safari), WhatsApp, Telegram, and Electron/Chromium editors accept ASCII, Cyrillic,
        // Arabic, and emoji reliably regardless of the active macOS keyboard layout.
        var units = Array(text.utf16)[...]
        while !units.isEmpty {
            guard valid() else { throw CancellationError() }
            let first = units[units.startIndex]
            if first == 0x000A || first == 0x000D {
                units = units.dropFirst(1)
                press(KeyCombo(keyCode: 36, shift: shiftReturnForNewline))
                try await Task.sleep(for: .milliseconds(10))
                continue
            }
            if first == 0x0009 {
                units = units.dropFirst(1)
                press(KeyCombo(keyCode: 48))
                try await Task.sleep(for: .milliseconds(8))
                continue
            }
            let size = ((0xD800...0xDBFF).contains(first) && units.count >= 2) ? 2 : 1
            let chunk = Array(units.prefix(size))
            units = units.dropFirst(size)
            for isDown in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown)
                e?.flags = []
                chunk.withUnsafeBufferPointer {
                    e?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress)
                }
                post(e)
            }
            try await Task.sleep(for: .milliseconds(first > 127 ? 8 : 6))
        }
    }

    func press(_ combo: KeyCombo) {
        var flags: CGEventFlags = []
        if combo.command { flags.insert(.maskCommand) }
        if combo.shift { flags.insert(.maskShift) }
        if combo.option { flags.insert(.maskAlternate) }
        if combo.control { flags.insert(.maskControl) }
        for isDown in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: isDown)
            e?.flags = flags
            post(e)

        }
    }

    /// Posts native macOS hardware media/volume control keys (NX_KEYTYPE_*).
    func pressMediaKey(_ key: NaturalIntent.MediaKey) {
        let code: Int
        let repeats: Int
        switch key {
        case .volumeUp: (code, repeats) = (0, 2)
        case .volumeDown: (code, repeats) = (1, 2)
        case .mute: (code, repeats) = (7, 1)
        case .playPause: (code, repeats) = (16, 1)
        case .nextTrack: (code, repeats) = (17, 1)
        case .previousTrack: (code, repeats) = (18, 1)
        }
        for _ in 0..<repeats {
            for state in [0xA, 0xB] {
                let data1 = (code << 16) | (state << 8)
                let flags = NSEvent.ModifierFlags(rawValue: UInt(state << 8))
                if let ev = NSEvent.otherEvent(
                    with: .systemDefined,
                    location: .zero,
                    modifierFlags: flags,
                    timestamp: 0,
                    windowNumber: 0,
                    context: nil,
                    subtype: 8,
                    data1: data1,
                    data2: -1)
                {
                    post(ev.cgEvent)
                }
            }
        }
    }
}
