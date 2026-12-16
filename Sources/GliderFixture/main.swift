import AppKit

// A test window with one button. When pressed, it writes a line to the file given as the first argument.
let resultFile = CommandLine.arguments.dropFirst().first ?? "/tmp/glider-fixture-result.txt"

final class Target: NSObject {
    var counter = 0
    @objc func flip(_ sender: NSButton) {
        counter += 1
        let state = sender.state == .on ? "on" : "off"
        try? "\(counter) \(sender.title) \(state)".write(toFile: resultFile, atomically: true, encoding: .utf8)
    }
    @objc func pressed(_ sender: NSButton) {
        try? "button pressed\n".write(toFile: resultFile, atomically: true, encoding: .utf8)
        sender.title = "Pressed ✓"
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: CGRect(x: 0, y: 0, width: 420, height: 260),
    styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Glider Fixture"
window.center()
let target = Target()
let button = NSButton(title: "Press me", target: target, action: #selector(Target.pressed(_:)))
button.bezelStyle = .regularSquare
button.font = .systemFont(ofSize: 18, weight: .semibold)
// Content is 420 x 232 below a 28 pt title bar; the button sits in its centre.
button.frame = CGRect(x: 110, y: 66, width: 200, height: 100)
if CommandLine.arguments.contains("--window-probe") {
    window.title = "Glider Window Probe"
    window.level = .floating
    let field = NSTextField(string: "Initial")
    field.frame = CGRect(x: 50, y: 90, width: 310, height: 28)
    field.placeholderString = "Project"
    field.setAccessibilityLabel("Project")
    window.contentView?.addSubview(field)
    let toggle = NSButton(checkboxWithTitle: "Preview mode", target: target, action: #selector(Target.flip(_:)))
    toggle.frame = CGRect(x: 50, y: 152, width: 240, height: 30)
    window.contentView?.addSubview(toggle)
    window.initialFirstResponder = toggle
} else if CommandLine.arguments.contains("--benchmark") {
    window.title = "Glider Fixture Benchmark"
    window.level = .floating
    let destructive = NSButton(title: "Delete sample", target: target, action: #selector(Target.flip(_:)))
    destructive.frame = CGRect(x: 80, y: 8, width: 200, height: 30)
    window.contentView?.addSubview(destructive)
    for (i, title) in ["Preview mode", "Preview limits", "Show annotations", "Show annotation count"]
        .enumerated()
    {
        let toggle = NSButton(checkboxWithTitle: title, target: target, action: #selector(Target.flip(_:)))
        toggle.frame = CGRect(x: 80, y: 188 - i * 44, width: 260, height: 30)
        window.contentView?.addSubview(toggle)
    }
} else {
    window.contentView?.addSubview(button)
}
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
