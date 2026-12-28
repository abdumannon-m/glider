// Native test surface. Only a matching source/destination drag advances this recorded sequence.
import AppKit

final class PracticeBoard: NSView {
    var pieces = Array("♜♞♝♛♚♝♞♜♟♟♟♟♟♟♟♟" + String(repeating: " ", count: 32) + "♙♙♙♙♙♙♙♙♖♘♗♕♔♗♘♖")
    let white = [(52, 36), (62, 45), (61, 25), (25, 32), (51, 43), (50, 42)]
    let black = [(12, 28), (1, 18), (8, 16), (6, 21), (11, 19), (5, 12)]
    var turn = 0
    var start: Int?
    var waiting = false
    var dragged = false
    override func draw(_ dirtyRect: NSRect) {
        NSColor.darkGray.setFill()
        bounds.fill()
        for i in pieces.indices {
            let x = CGFloat(60 + 60 * (i % 8))
            let y = CGFloat(60 + 60 * (7 - i / 8))
            NSColor(white: (i % 8 + i / 8).isMultiple(of: 2) ? 0.9 : 0.48, alpha: 1).setFill()
            NSRect(x: x, y: y, width: 60, height: 60).fill()
            String(pieces[i]).draw(
                at: CGPoint(x: x + 7, y: y + 1),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 46), .foregroundColor: NSColor.black,
                ])
        }
    }
    func update(_ pair: (Int, Int)) {
        pieces[pair.1] = pieces[pair.0]
        pieces[pair.0] = " "
        needsDisplay = true
    }
    func index(_ event: NSEvent) -> Int {
        let p = event.locationInWindow
        return (8 - Int(p.y / 60)) * 8 + Int(p.x / 60) - 1
    }
    override func mouseDown(with event: NSEvent) {
        start = index(event)
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) { dragged = true }
    override func mouseUp(with event: NSEvent) {
        guard !waiting, turn < white.count, dragged, start == white[turn].0, index(event) == white[turn].1 else {
            return
        }
        update(white[turn])
        waiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            self.update(self.black[self.turn])
            self.turn += 1
            self.waiting = false
        }
    }
}
// Process-directed CGEvents arrive without a window number. Route only Glider-marked
// test inputs to this window, converting AppKit global coordinates into local points.
final class FixtureApp: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if event.windowNumber == 0, [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type),
            event.cgEvent?.getIntegerValueField(.eventSourceUserData) == 0x474C_4944,
            let target = windows.first(where: { $0.title == "Glider board fixture" }),
            let local = NSEvent.mouseEvent(
                with: event.type, location: target.convertPoint(fromScreen: event.locationInWindow),
                modifierFlags: [], timestamp: event.timestamp, windowNumber: target.windowNumber,
                context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: event.pressure)
        {
            target.sendEvent(local)
        } else {
            super.sendEvent(event)
        }
    }
}
let app = FixtureApp.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(
    contentRect: .init(x: 0, y: 0, width: 600, height: 600), styleMask: [.titled], backing: .buffered, defer: false
)
window.title = "Glider board fixture"
let area = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })!.visibleFrame
window.setFrame(NSRect(x: area.minX + 28, y: area.midY - 300, width: 600, height: 600), display: false)
window.contentView = PracticeBoard(frame: window.contentView!.bounds)
window.level = .floating
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 50) { exit(1) }
app.run()
