import AppKit
import QuartzCore

/// A see-through, click-through layer over every screen. It draws Glider's own aerodynamic wing pointer,
/// slipstream glide trails, click sonar bursts, "look here" reticles, and a soft edge glow while active.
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

    /// Fly Glider's wing pointer to a global screen point (top-left origin) and wait for it to arrive.
    func flyPointer(to p: CGPoint, duration: Double = 0.22) async {
        guard let (view, local) = locate(p) else { return }
        windows.values.forEach { if $0.1 !== view { $0.1.hidePointer() } }
        view.movePointer(to: local, duration: duration)
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
    }

    func feedback(_ p: CGPoint, duration: Double = 0.065) {
        guard let (view, local) = locate(p) else { return }
        windows.values.forEach { if $0.1 !== view { $0.1.hidePointer() } }
        view.movePointer(to: local, duration: duration)
        pulse(at: p)
    }

    func pulse(at p: CGPoint) {
        guard let (view, local) = locate(p) else { return }
        view.clickBurst(at: local)
    }

    func pointAt(_ p: CGPoint, label: String) {
        guard let (view, local) = locate(p) else { return }
        view.reticle(at: local, label: label, hold: 4)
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
    private let pointer = CALayer()
    private let glowLayer = CAGradientLayer()
    private var transientLayers: [CALayer] = []

    var glow = false { didSet { glowLayer.opacity = glow ? 1 : 0 } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(glowLayer)
        glowLayer.frame = bounds
        glowLayer.type = .radial
        glowLayer.colors = [
            NSColor.clear.cgColor,
            NSColor.clear.cgColor,
            NSColor(calibratedRed: 0.24, green: 0.72, blue: 1.0, alpha: 0.22).cgColor,
            NSColor(calibratedRed: 0.42, green: 0.34, blue: 0.98, alpha: 0.26).cgColor,
        ]
        glowLayer.locations = [0, 0.84, 0.94, 1]
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.04, y: 1.04)
        glowLayer.opacity = 0

        buildGliderWingPointer()
        pointer.opacity = 0
        layer?.addSublayer(pointer)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Builds Glider's signature swept delta-wing pointer whose sharp nose lands precisely at `(0, 0)`.
    private func buildGliderWingPointer() {
        let box = CGRect(x: -6, y: -32, width: 36, height: 36)
        pointer.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)

        // Aerodynamic swept glider wing silhouette (AppKit +y up: tip at (0,0), wings sweeping down-right).
        let wingPath = CGMutablePath()
        wingPath.move(to: CGPoint(x: 0, y: 0))
        wingPath.addQuadCurve(to: CGPoint(x: 24, y: -9), control: CGPoint(x: 13.5, y: -1.2))
        wingPath.addQuadCurve(to: CGPoint(x: 11.5, y: -13.2), control: CGPoint(x: 16.5, y: -11.8))
        wingPath.addQuadCurve(to: CGPoint(x: 8.5, y: -25.5), control: CGPoint(x: 10.6, y: -19.2))
        wingPath.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: 1.8, y: -12.5))
        wingPath.closeSubpath()

        // Outer crisp contrast shadow so the white edge and cyan-violet wing pop on BOTH white and dark apps.
        let shadowBacking = CAShapeLayer()
        shadowBacking.path = wingPath
        shadowBacking.fillColor = NSColor(calibratedRed: 0.06, green: 0.10, blue: 0.28, alpha: 0.95).cgColor
        shadowBacking.shadowColor = NSColor(calibratedRed: 0.06, green: 0.10, blue: 0.28, alpha: 1).cgColor
        shadowBacking.shadowOpacity = 0.48
        shadowBacking.shadowRadius = 4.5
        shadowBacking.shadowOffset = CGSize(width: 0, height: -2)
        pointer.addSublayer(shadowBacking)

        // Subtle electric cyan ambient halo behind the wing.
        let halo = CAShapeLayer()
        halo.path = wingPath
        halo.fillColor = NSColor.clear.cgColor
        halo.shadowColor = NSColor(calibratedRed: 0.18, green: 0.78, blue: 1.0, alpha: 1).cgColor
        halo.shadowOpacity = 0.55
        halo.shadowRadius = 8
        halo.shadowOffset = .zero
        pointer.addSublayer(halo)

        // Luminous Glider brand gradient (ice cyan nose -> electric cobalt -> vivid indigo-violet wingtips).
        let gradient = CAGradientLayer()
        gradient.frame = box
        gradient.colors = [
            NSColor(calibratedRed: 0.58, green: 0.95, blue: 1.0, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.12, green: 0.58, blue: 1.0, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.44, green: 0.24, blue: 0.98, alpha: 1).cgColor,
        ]
        gradient.locations = [0.0, 0.45, 0.92]
        gradient.startPoint = CGPoint(x: 0.15, y: 0.92)
        gradient.endPoint = CGPoint(x: 0.85, y: 0.15)

        let maskLayer = CAShapeLayer()
        var shift = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        maskLayer.path = wingPath.copy(using: &shift)
        gradient.mask = maskLayer
        pointer.addSublayer(gradient)

        // Subtle upper-wing facet highlight for sculpted 3D folded-glider depth.
        let upperFacetPath = CGMutablePath()
        upperFacetPath.move(to: CGPoint(x: 0, y: 0))
        upperFacetPath.addQuadCurve(to: CGPoint(x: 24, y: -9), control: CGPoint(x: 13.5, y: -1.2))
        upperFacetPath.addQuadCurve(to: CGPoint(x: 11.5, y: -13.2), control: CGPoint(x: 16.5, y: -11.8))
        upperFacetPath.closeSubpath()
        let facet = CAShapeLayer()
        facet.path = upperFacetPath
        facet.fillColor = NSColor.white.withAlphaComponent(0.30).cgColor
        pointer.addSublayer(facet)

        // Crisp white rim hairline so the silhouette stays razor-sharp against any wallpaper or window.
        let rim = CAShapeLayer()
        rim.path = wingPath
        rim.fillColor = nil
        rim.strokeColor = NSColor.white.withAlphaComponent(0.95).cgColor
        rim.lineWidth = 1.35
        rim.lineJoin = .round
        pointer.addSublayer(rim)
    }

    func hidePointer() { pointer.opacity = 0 }

    func movePointer(to p: CGPoint, duration: Double) {
        let wasHidden = pointer.opacity == 0
        let from = wasHidden ? p : pointer.position
        pointer.opacity = 1
        let distance = hypot(p.x - from.x, p.y - from.y)
        if !wasHidden && distance > 28 {
            addGlideTrail(from: from, to: p, duration: max(0.16, duration))
        }
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: from)
        anim.toValue = NSValue(point: p)
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pointer.position = p
        CATransaction.commit()
        pointer.add(anim, forKey: "fly")
    }

    /// Brief luminous slipstream ribbon left behind as the Glider wing flies across the screen.
    private func addGlideTrail(from: CGPoint, to: CGPoint, duration: Double) {
        let trail = CAShapeLayer()
        let path = CGMutablePath()
        path.move(to: from)
        path.addLine(to: to)
        trail.path = path
        trail.fillColor = nil
        trail.strokeColor = NSColor(calibratedRed: 0.28, green: 0.84, blue: 1.0, alpha: 0.72).cgColor
        trail.lineWidth = 2.6
        trail.lineCap = .round
        trail.shadowColor = NSColor(calibratedRed: 0.40, green: 0.36, blue: 1.0, alpha: 1).cgColor
        trail.shadowOpacity = 0.65
        trail.shadowRadius = 5
        trail.shadowOffset = .zero
        layer?.insertSublayer(trail, below: pointer)
        transientLayers.append(trail)

        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = duration * 0.75
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let erase = CABasicAnimation(keyPath: "strokeStart")
        erase.fromValue = 0
        erase.toValue = 1
        erase.beginTime = CACurrentMediaTime() + duration * 0.18
        erase.duration = duration + 0.16
        erase.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        erase.fillMode = .forwards
        erase.isRemovedOnCompletion = false

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.85
        fade.toValue = 0
        fade.duration = duration + 0.22
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false

        trail.add(draw, forKey: "draw")
        trail.add(erase, forKey: "erase")
        trail.add(fade, forKey: "fade")

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.28) { [weak self, weak trail] in
            guard let trail else { return }
            trail.removeFromSuperlayer()
            self?.transientLayers.removeAll { $0 === trail }
        }
    }

    /// Dual cyan-violet sonar burst + subtle tactile dip on the Glider wing when clicking.
    func clickBurst(at p: CGPoint) {
        let dip = CAKeyframeAnimation(keyPath: "transform.scale")
        dip.values = [1.0, 0.86, 1.03, 1.0]
        dip.keyTimes = [0, 0.35, 0.75, 1.0]
        dip.duration = 0.22
        pointer.add(dip, forKey: "tap")

        let specs: [(NSColor, CGFloat, Double)] = [
            (NSColor(calibratedRed: 0.26, green: 0.86, blue: 1.0, alpha: 1), 18, 0.26),
            (NSColor(calibratedRed: 0.44, green: 0.38, blue: 1.0, alpha: 0.85), 26, 0.34),
        ]
        for (color, radius, dur) in specs {
            let ring = CAShapeLayer()
            ring.position = p
            ring.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
            ring.fillColor = color.withAlphaComponent(0.10).cgColor
            ring.strokeColor = color.cgColor
            ring.lineWidth = 2.0
            layer?.insertSublayer(ring, below: pointer)
            transientLayers.append(ring)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.25
            scale.toValue = 1.05
            scale.duration = dur
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            scale.fillMode = .forwards
            scale.isRemovedOnCompletion = false

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.95
            fade.toValue = 0
            fade.duration = dur
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false

            ring.add(scale, forKey: "scale")
            ring.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + dur + 0.05) { [weak self, weak ring] in
                guard let ring else { return }
                ring.removeFromSuperlayer()
                self?.transientLayers.removeAll { $0 === ring }
            }
        }
    }

    /// Clean cyan-indigo highlight reticle + dark glass callout pill for "point at ..." and Demo.
    func reticle(at p: CGPoint, label: String?, hold: Double) {
        let radius: CGFloat = 26
        let accent = NSColor(calibratedRed: 0.28, green: 0.84, blue: 1.0, alpha: 1)
        let container = CALayer()
        let ring = CAShapeLayer()
        ring.position = p
        ring.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
        ring.fillColor = accent.withAlphaComponent(0.10).cgColor
        ring.strokeColor = accent.cgColor
        ring.lineWidth = 2.4
        ring.shadowColor = NSColor(calibratedRed: 0.42, green: 0.36, blue: 1.0, alpha: 1).cgColor
        ring.shadowOpacity = 0.55
        ring.shadowRadius = 6
        ring.shadowOffset = .zero
        container.addSublayer(ring)

        if let label, !label.isEmpty {
            let text = CATextLayer()
            text.string = label
            text.fontSize = 12.5
            text.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            text.foregroundColor = NSColor.white.cgColor
            text.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.14, alpha: 0.90).cgColor
            text.borderColor = accent.withAlphaComponent(0.65).cgColor
            text.borderWidth = 1.0
            text.cornerRadius = 8
            text.alignmentMode = .center
            text.contentsScale = window?.backingScaleFactor ?? 2
            let width = min(320, CGFloat(label.count) * 7.6 + 22)
            text.frame = CGRect(x: p.x - width / 2, y: p.y - radius - 32, width: width, height: 24)
            container.addSublayer(text)
        }
        layer?.insertSublayer(container, below: pointer)
        transientLayers.append(container)

        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.65
        pop.toValue = 1.0
        pop.duration = 0.20
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(pop, forKey: "pop")

        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self, weak container] in
            guard let container else { return }
            CATransaction.begin()
            CATransaction.setCompletionBlock { container.removeFromSuperlayer() }
            container.opacity = 0
            CATransaction.commit()
            self?.transientLayers.removeAll { $0 === container }
        }
    }

    func clearAll() {
        transientLayers.forEach { $0.removeFromSuperlayer() }
        transientLayers = []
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
