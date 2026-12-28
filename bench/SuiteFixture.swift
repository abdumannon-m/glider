import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(
    contentRect: CGRect(x: 0, y: 0, width: 520, height: 388), styleMask: [.titled], backing: .buffered,
    defer: false)
window.title = "Glider 04 isolated test"
if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
    let area = screen.visibleFrame
    window.setFrameOrigin(NSPoint(x: area.minX + 28, y: area.midY - window.frame.height / 2))
} else {
    window.center()
}
window.level = .floating
let labels = Array(CommandLine.arguments.dropFirst())
let root = window.contentView!
for (i, label) in (Array(labels.prefix(5)) + ["Duplicate", "Duplicate"]).enumerated() {
    let button = NSButton(checkboxWithTitle: label, target: nil, action: nil)
    button.frame = CGRect(x: 24, y: 342 - i * 35, width: 320, height: 29)
    root.addSubview(button)
    if i == 0 { window.initialFirstResponder = button }
}
for (i, label) in labels.suffix(2).enumerated() {
    let field = NSTextField(string: "Initial")
    field.frame = CGRect(x: 24, y: 60 - i * 36, width: 330, height: 28)
    field.placeholderString = label
    field.setAccessibilityLabel(label)
    root.addSubview(field)
}
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
