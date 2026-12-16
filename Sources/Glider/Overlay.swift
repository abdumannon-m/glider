import AppKit
import QuartzCore

/// A see-through, click-through layer over every screen. It draws Glider's own pointer,
/// "look here" rings, and a soft edge glow while Glider is in control.
@MainActor
final class Overlay {
    private var windows: [CGDirectDisplayID: (NSWindow, OverlayView)] = [:]

    func rebuild() {
        windows.values.forEach { $0.0.orderOut(nil) }
        windows = [:]
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = true
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.hasShadow = false
            let v = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
            w.contentView = v
            w.orderFrontRegardless()
            windows[id] = (w, v)
        }
    }

    func setActive(_ on: Bool) { windows.values.forEach { $0.1.glow = on } }

    /// Fly Glider's pointer to a global screen point (top-left origin) and wait for it to arrive.
    func flyPointer(to p: CGPoint, duration: Double = 0.22) async {
        guard let (view, local) = locate(p) else { return }
        windows.values.forEach { if $0.1 !== view { $0.1.hidePointer() } }
        view.movePointer(to: local, duration: duration)
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
    }

    func feedback(_ p: CGPoint, duration: Double = 0.065) {
        guard let (view,local) = locate(p) else { return }
        windows.values.forEach { if $0.1 !== view { $0.1.hidePointer() } }
        view.movePointer(to:local,duration:duration)
        pulse(at:p)
    }

    func pulse(at p: CGPoint) {
        guard let (view, local) = locate(p) else { return }
        view.ring(at: local, label: nil, color: .white, radius: 16, hold: 0.25)
    }

    func pointAt(_ p: CGPoint, label: String) {
        guard let (view, local) = locate(p) else { return }
        view.ring(at: local, label: label, color: NSColor(calibratedRed: 1, green: 0.78, blue: 0.3, alpha: 1), radius: 30, hold: 4)
    }

    func clear() { windows.values.forEach { $0.1.clearAll() } }

    /// Global point (top-left origin) -> the overlay view on that screen and a point inside it.
    private func locate(_ p: CGPoint) -> (OverlayView, CGPoint)? {
        for (id, (_, view)) in windows {
            let b = CGDisplayBounds(id)
            if b.contains(p) {
                return (view, CGPoint(x: p.x - b.minX, y: b.height - (p.y - b.minY)))
            }
        }
        return nil
    }
}

final class OverlayView: NSView {
    private let pointer = CAShapeLayer()
    private let glowLayer = CAGradientLayer()
    private var rings: [CALayer] = []

    var glow = false { didSet { glowLayer.opacity = glow ? 1 : 0 } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(glowLayer)
        glowLayer.frame = bounds
        glowLayer.type = .radial
        glowLayer.colors = [NSColor.clear.cgColor, NSColor.clear.cgColor,
                            NSColor(calibratedRed: 0.35, green: 0.75, blue: 1, alpha: 0.28).cgColor]
        glowLayer.locations = [0, 0.82, 1]
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.05, y: 1.05)
        glowLayer.opacity = 0

        // Glider's pointer: a small filled dot with a white edge, distinct from the system arrow.
        let r: CGFloat = 9
        pointer.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil)
        pointer.fillColor = NSColor(calibratedRed: 0.24, green: 0.62, blue: 1, alpha: 0.95).cgColor
        pointer.strokeColor = NSColor.white.cgColor
        pointer.lineWidth = 2.5
        pointer.shadowOpacity = 0.35
        pointer.shadowRadius = 4
        pointer.opacity = 0
        layer?.addSublayer(pointer)
    }

    required init?(coder: NSCoder) { fatalError() }

    func hidePointer() { pointer.opacity = 0 }

    func movePointer(to p: CGPoint, duration: Double) {
        let from = pointer.opacity == 0 ? p : pointer.position
        pointer.opacity = 1
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: from)
        anim.toValue = NSValue(point: p)
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pointer.position = p
        CATransaction.commit()
        pointer.add(anim, forKey: "fly")
    }

    func ring(at p: CGPoint, label: String?, color: NSColor, radius: CGFloat, hold: Double) {
        let container = CALayer()
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        ring.fillColor = color.withAlphaComponent(0.12).cgColor
        ring.strokeColor = color.cgColor
        ring.lineWidth = 3
        container.addSublayer(ring)
        if let label, !label.isEmpty {
            let text = CATextLayer()
            text.string = label
            text.fontSize = 13
            text.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            text.foregroundColor = NSColor.black.cgColor
            text.backgroundColor = color.cgColor
            text.cornerRadius = 6
            text.alignmentMode = .center
            text.contentsScale = window?.backingScaleFactor ?? 2
            let width = min(320, CGFloat(label.count) * 7.5 + 18)
            text.frame = CGRect(x: p.x - width / 2, y: p.y - radius - 30, width: width, height: 22)
            container.addSublayer(text)
        }
        layer?.addSublayer(container)
        rings.append(container)
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.6; pop.toValue = 1; pop.duration = 0.18
        ring.add(pop, forKey: "pop")
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self, weak container] in
            guard let container else { return }
            CATransaction.begin()
            CATransaction.setCompletionBlock { container.removeFromSuperlayer() }
            container.opacity = 0
            CATransaction.commit()
            self?.rings.removeAll { $0 === container }
        }
    }

    func clearAll() {
        rings.forEach { $0.removeFromSuperlayer() }
        rings = []
        pointer.opacity = 0
    }

    override func layout() {
        super.layout()
        glowLayer.frame = bounds
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }
}
