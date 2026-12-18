import AppKit
import Carbon.HIToolbox
import GliderCore

/// Watches the person's own mouse and keyboard: Esc twice stops Glider, and any other
/// input while Glider is acting hands control straight back to the person.
@MainActor
final class InputWatcher {
    private var monitors: [Any] = []
    private var esc = DoublePressDetector(window: 1.0)
    private var moveDistance: CGFloat = 0
    private var lastMoveTime: TimeInterval = 0
    var onEscTwice: (() -> Void)?
    var onPersonInput: ((Bool) -> Void)?

    func start() {
        let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.see(e) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            MainActor.assumeIsolated { self?.seeEsc(e) }
            return e
        }) { monitors.append(m) }
    }

    private func see(_ e: NSEvent) {
        // Our own synthetic events carry a marker; ignore them.
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == InputExecutor.marker { return }
        if e.type == .keyDown && e.keyCode == UInt16(kVK_Escape) { seeEsc(e); return }
        if e.type == .mouseMoved {
            if e.timestamp - lastMoveTime > 0.35 { moveDistance = 0 }
            lastMoveTime = e.timestamp
            moveDistance += hypot(e.deltaX, e.deltaY)
            guard moveDistance >= 45 else { return }
            moveDistance = 0
            onPersonInput?(true)
            return
        }
        moveDistance = 0
        onPersonInput?(false)
    }

    private func seeEsc(_ e: NSEvent) {
        guard e.keyCode == UInt16(kVK_Escape) else { return }
        if esc.press(at: e.timestamp) { onEscTwice?() }
    }
}

/// A configurable system-wide shortcut (default Control+Option+Space) supporting both Toggle and Push-to-Talk.
final class Hotkey {
    private var ref: EventHotKeyRef?
    private static var onPress: (() -> Void)?
    private static var onRelease: (() -> Void)?
    private static var handlerInstalled = false
    private(set) var config: HotkeyConfig

    init(config: HotkeyConfig = .defaultToggle, onPress: @escaping () -> Void, onRelease: @escaping () -> Void = {}) {
        self.config = config
        Hotkey.onPress = onPress
        Hotkey.onRelease = onRelease
        if !Hotkey.handlerInstalled {
            Hotkey.handlerInstalled = true
            var specs = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
            ]
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                let kind = GetEventKind(event)
                DispatchQueue.main.async {
                    if kind == UInt32(kEventHotKeyPressed) {
                        Hotkey.onPress?()
                    } else if kind == UInt32(kEventHotKeyReleased) {
                        Hotkey.onRelease?()
                    }
                }
                return noErr
            }, 2, &specs, nil, nil)
        }
        register(config)
    }

    func update(_ newConfig: HotkeyConfig) {
        config = newConfig
        register(newConfig)
    }

    private func register(_ cfg: HotkeyConfig) {
        if let ref {
            UnregisterEventHotKey(ref)
            self.ref = nil
        }
        let id = EventHotKeyID(signature: OSType(0x474C_4944), id: 1)
        RegisterEventHotKey(cfg.keyCode, cfg.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
    }
}
