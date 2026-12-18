import AppKit
import GliderCore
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
        view.ring(at: local, label: nil, color: .white, radius: 16, hold: 0.25)
    }

    func pointAt(_ p: CGPoint, label: String) {
        guard let (view, local) = locate(p) else { return }
        view.ring(at: local, label: label, color: NSColor(calibratedRed: 1, green: 0.78, blue: 0.3, alpha: 1), radius: 30, hold: 4)
    }

    /// Shows a non-destructive Dry-Run preview ring and moves Glider's wing pointer without clicking.
    func previewAction(at p: CGPoint, label: String) {
        guard let (view, local) = locate(p) else { return }
        windows.values.forEach { if $0.1 !== view { $0.1.hidePointer() } }
        view.movePointer(to: local, duration: 0.16)
        view.ring(
            at: local,
            label: "DRY RUN · " + label,
            color: NSColor(calibratedRed: 0.22, green: 0.78, blue: 1.0, alpha: 1),
            radius: 26,
            hold: 3.2,
            dashed: true)
    }

    /// Renders a visual coaching overlay (circle, highlight box, or pointing arrow) in Guide mode.
    func guideAnnotate(rect: CGRect, style: GuideStyle, label: String) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let (view, localCenter) = locate(center),
            let (_, localTL) = locate(CGPoint(x: rect.minX, y: rect.minY)),
            let (_, localBR) = locate(CGPoint(x: rect.maxX, y: rect.maxY))
        else { return }
        let localRect = CGRect(
            x: min(localTL.x, localBR.x),
            y: min(localTL.y, localBR.y),
            width: max(20, abs(localBR.x - localTL.x)),
            height: max(18, abs(localBR.y - localTL.y)))
        view.movePointer(to: localCenter, duration: 0.22)
        view.guideShape(rect: localRect, center: localCenter, style: style, label: label, hold: 5.5)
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
    private let borderHost = CALayer()
    private let bloomBorder = CALayer()
    private let bloomMask = CAShapeLayer()
    private let bloomBeam = CAGradientLayer()
    private let crispBorder = CALayer()
    private let crispMask = CAShapeLayer()
    private let crispBeam = CAGradientLayer()
    private let softBorder = CALayer()
    private let softMask = CAShapeLayer()
    private let softBeam = CAGradientLayer()
    private var transientLayers: [CALayer] = []

    var glow = false {
        didSet {
            guard glow != oldValue else { return }
            updateBorderBeamState()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        buildBorderBeam()
        layer?.addSublayer(borderHost)

        buildGliderWingPointer()
        pointer.opacity = 0
        layer?.addSublayer(pointer)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Builds a calm, thin screen-edge border with a subtle blue light gliding smoothly in one direction.
    /// Easy on the eyes for long sessions while clearly showing Glider is active.
    private func buildBorderBeam() {
        borderHost.opacity = 0

        let beamColors: [CGColor] = [
            NSColor(calibratedRed: 0.26, green: 0.58, blue: 0.98, alpha: 0.22).cgColor,
            NSColor(calibratedRed: 0.32, green: 0.66, blue: 1.00, alpha: 0.40).cgColor,
            NSColor(calibratedRed: 0.44, green: 0.78, blue: 1.00, alpha: 0.68).cgColor,
            NSColor(calibratedRed: 0.64, green: 0.88, blue: 1.00, alpha: 0.92).cgColor,
            NSColor(calibratedRed: 0.34, green: 0.68, blue: 1.00, alpha: 0.34).cgColor,
            NSColor(calibratedRed: 0.26, green: 0.58, blue: 0.98, alpha: 0.22).cgColor,
            NSColor(calibratedRed: 0.26, green: 0.58, blue: 0.98, alpha: 0.22).cgColor,
        ]
        let beamLocations: [NSNumber] = [0.0, 0.11, 0.18, 0.22, 0.26, 0.32, 1.0]

        func configureBeam(_ beam: CAGradientLayer) {
            beam.type = .conic
            beam.colors = beamColors
            beam.locations = beamLocations
            beam.startPoint = CGPoint(x: 0.5, y: 0.5)
            beam.endPoint = CGPoint(x: 1.0, y: 0.5)
        }

        // Layer 1: Wide, gentle ambient blue bloom that travels with the beam.
        configureBeam(bloomBeam)
        bloomMask.fillColor = nil
        bloomMask.strokeColor = NSColor.white.cgColor
        bloomMask.lineWidth = 18.0
        bloomBorder.opacity = 0.22
        bloomBorder.shadowColor = NSColor(calibratedRed: 0.30, green: 0.68, blue: 1.0, alpha: 1).cgColor
        bloomBorder.shadowOpacity = 0.55
        bloomBorder.shadowRadius = 14
        bloomBorder.shadowOffset = .zero
        bloomBorder.addSublayer(bloomBeam)
        bloomBorder.mask = bloomMask
        borderHost.addSublayer(bloomBorder)

        // Layer 2: Mid-width luminous blue halo hugging the perimeter.
        configureBeam(softBeam)
        softMask.fillColor = nil
        softMask.strokeColor = NSColor.white.cgColor
        softMask.lineWidth = 8.5
        softBorder.opacity = 0.42
        softBorder.addSublayer(softBeam)
        softBorder.mask = softMask
        borderHost.addSublayer(softBorder)

        // Layer 3: Crisp 2.8pt perimeter core carrying the directional sheen.
        configureBeam(crispBeam)
        crispMask.fillColor = nil
        crispMask.strokeColor = NSColor.white.cgColor
        crispMask.lineWidth = 2.8
        crispBorder.addSublayer(crispBeam)
        crispBorder.mask = crispMask
        borderHost.addSublayer(crispBorder)

        layoutBorderBeam()
    }

    private func layoutBorderBeam() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        borderHost.frame = bounds
        bloomBorder.frame = bounds
        softBorder.frame = bounds
        crispBorder.frame = bounds

        let side = ceil(hypot(bounds.width, bounds.height)) + 8
        let beamBounds = CGRect(x: 0, y: 0, width: side, height: side)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        for beam in [bloomBeam, softBeam, crispBeam] {
            beam.bounds = beamBounds
            beam.position = center
        }

        let insetCrisp = bounds.insetBy(dx: 1.4, dy: 1.4)
        crispMask.frame = bounds
        crispMask.path = CGPath(roundedRect: insetCrisp, cornerWidth: 10, cornerHeight: 10, transform: nil)

        let insetSoft = bounds.insetBy(dx: 4.0, dy: 4.0)
        softMask.frame = bounds
        softMask.path = CGPath(roundedRect: insetSoft, cornerWidth: 12, cornerHeight: 12, transform: nil)

        let insetBloom = bounds.insetBy(dx: 7.5, dy: 7.5)
        bloomMask.frame = bounds
        bloomMask.path = CGPath(roundedRect: insetBloom, cornerWidth: 15, cornerHeight: 15, transform: nil)
        CATransaction.commit()
    }

    private func updateBorderBeamState() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.32)
        borderHost.opacity = glow ? 1 : 0
        CATransaction.commit()

        if glow && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0.0
            spin.toValue = -Double.pi * 2.0  // smooth one-direction clockwise sweep
            spin.duration = 7.5
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            for beam in [bloomBeam, softBeam, crispBeam] {
                if beam.animation(forKey: "borderBeamSpin") == nil {
                    beam.add(spin, forKey: "borderBeamSpin")
                }
            }
        } else {
            for beam in [bloomBeam, softBeam, crispBeam] {
                beam.removeAnimation(forKey: "borderBeamSpin")
            }
        }
    }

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

    /// Original clean ring highlight for clicks, Dry-Run previews, and "point at ..." callouts.
    func ring(at p: CGPoint, label: String?, color: NSColor, radius: CGFloat, hold: Double, dashed: Bool = false) {
        let dip = CAKeyframeAnimation(keyPath: "transform.scale")
        dip.values = [1.0, 0.88, 1.02, 1.0]
        dip.keyTimes = [0, 0.35, 0.75, 1.0]
        dip.duration = 0.20
        pointer.add(dip, forKey: "tap")

        let container = CALayer()
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        ring.fillColor = color.withAlphaComponent(dashed ? 0.10 : 0.12).cgColor
        ring.strokeColor = color.cgColor
        ring.lineWidth = dashed ? 2.5 : 3
        if dashed { ring.lineDashPattern = [6, 4] }
        container.addSublayer(ring)
        if let label, !label.isEmpty {
            container.addSublayer(makeCalloutLabel(label, centerX: p.x, y: p.y - radius - 30, color: color))
        }
        layer?.insertSublayer(container, below: pointer)
        transientLayers.append(container)
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.6
        pop.toValue = 1
        pop.duration = 0.18
        ring.add(pop, forKey: "pop")
        scheduleFadeOut(container, after: hold)
    }

    /// Guide mode visual coaching shape: circle, highlight box, or pointing arrow with callout label.
    func guideShape(rect: CGRect, center: CGPoint, style: GuideStyle, label: String, hold: Double) {
        let color = NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.24, alpha: 1.0)
        let container = CALayer()
        let shape = CAShapeLayer()
        shape.strokeColor = color.cgColor
        shape.lineWidth = 3.0
        shape.lineCap = .round
        shape.lineJoin = .round

        let labelY: CGFloat
        switch style {
        case .circle:
            let r = max(24, min(68, hypot(rect.width, rect.height) * 0.55))
            shape.path = CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
            shape.fillColor = color.withAlphaComponent(0.14).cgColor
            labelY = center.y - r - 30
        case .box:
            let padded = rect.insetBy(dx: -5, dy: -4)
            shape.path = CGPath(roundedRect: padded, cornerWidth: 8, cornerHeight: 8, transform: nil)
            shape.fillColor = color.withAlphaComponent(0.16).cgColor
            labelY = padded.minY - 30
        case .arrow:
            let start = CGPoint(x: center.x - 68, y: center.y + 46)
            let end = CGPoint(x: center.x - 10, y: center.y + 6)
            let p = CGMutablePath()
            p.move(to: start)
            p.addQuadCurve(to: end, control: CGPoint(x: start.x + 18, y: end.y + 24))
            // Arrowhead
            let angle = atan2(end.y - (end.y + 24), end.x - (start.x + 18))
            let headLen: CGFloat = 13
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle - 0.5), y: end.y - headLen * sin(angle - 0.5)))
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle + 0.5), y: end.y - headLen * sin(angle + 0.5)))
            shape.path = p
            shape.fillColor = nil
            shape.lineWidth = 3.5
            labelY = start.y + 8
        }

        container.addSublayer(shape)
        if !label.isEmpty {
            container.addSublayer(makeCalloutLabel(label, centerX: center.x, y: max(12, labelY), color: color))
        }
        layer?.insertSublayer(container, below: pointer)
        transientLayers.append(container)
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0
        fadeIn.toValue = 1
        fadeIn.duration = 0.18
        container.add(fadeIn, forKey: "in")
        scheduleFadeOut(container, after: hold)
    }

    private func makeCalloutLabel(_ label: String, centerX: CGFloat, y: CGFloat, color: NSColor) -> CATextLayer {
        let text = CATextLayer()
        text.string = label
        text.fontSize = 12.5
        text.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        text.foregroundColor = NSColor.black.cgColor
        text.backgroundColor = color.cgColor
        text.cornerRadius = 6
        text.alignmentMode = .center
        text.contentsScale = window?.backingScaleFactor ?? 2
        let width = min(340, CGFloat(label.count) * 7.4 + 20)
        let clampedX = max(10, min(bounds.width - width - 10, centerX - width / 2))
        text.frame = CGRect(x: clampedX, y: max(10, min(bounds.height - 32, y)), width: width, height: 22)
        return text
    }

    private func scheduleFadeOut(_ container: CALayer, after hold: Double) {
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
        layoutBorderBeam()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }
}
