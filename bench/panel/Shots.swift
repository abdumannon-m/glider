// Renders Glider's real panel in fixed states and saves one PNG per state.
// Usage: Shots <outDir> [light|dark]
import AppKit
import GliderCore
import SwiftUI

@MainActor
final class Shots {
    let out: URL
    let agent = Agent(fixturePID: nil)
    var panel: NSPanel!
        init(out: URL) { self.out = out }

    func makeWindows() {
        // The real controller, so the shots also check that the window follows its content.
        let controller = PanelController(agent: agent)
        panel = controller.panel
        panel.setFrameOrigin(CGPoint(x: 160, y: 200))
        panel.orderFrontRegardless()
        keep = controller
    }
    var keep: AnyObject?
    var keepController: PanelController? { keep as? PanelController }

    func reset() {
        agent.phase = .idle; agent.said = ""; agent.activity = []; agent.pending = nil
        agent.isOn = false; agent.listedControls = []; agent.lastCost = ""; agent.dictating = false
        keepController?.uiState.setHovering(true)
        keepController?.uiState.onHitRectChange = nil
        agent.permissions = Permissions(screen: true, control: true, mic: true)
    }

    func capture(_ name: String) async {
        try? await Task.sleep(nanoseconds: 900_000_000)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-l\(panel.windowNumber)", out.appendingPathComponent("\(name).png").path]
        try? p.run(); p.waitUntilExit()
        print("shot", name, panel.frame.size, (panel.contentView as? NSView)?.fittingSize ?? .zero)
    }

    /// Sends Return and Esc to the panel itself (never to other apps) and checks the answers.
    func keyCheck() async {
        func key(_ code: UInt16, _ chars: String) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: panel.windowNumber, context: nil, characters: chars,
                    charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) { panel.sendEvent(e) }
            }
        }
        var answers: [Bool] = []
        func ask() async {
            agent.pending = Agent.Pending(reason: "com.apple.mail · Click · Delete draft", resolve: { answers.append($0) })
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        await ask()
        print("KEY panel is key:", panel.isKeyWindow)
        key(36, "\r")                       // early Return: must be ignored
        try? await Task.sleep(nanoseconds: 200_000_000)
        print("KEY early Return answered:", answers, "still asking:", agent.pending != nil)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        key(36, "\r")                       // armed Return: allows
        try? await Task.sleep(nanoseconds: 200_000_000)
        print("KEY late Return answered:", answers, "still asking:", agent.pending != nil, "key after:", panel.isKeyWindow)
        await ask()
        key(53, "\u{1b}")                   // Esc: declines at once
        try? await Task.sleep(nanoseconds: 200_000_000)
        print("KEY Esc answered:", answers, "still asking:", agent.pending != nil)
    }

    func run() async {
        makeWindows()
        try? await Task.sleep(nanoseconds: 900_000_000)  // let onAppear's permission refresh happen

        reset()
        agent.permissions = Permissions(screen: false, control: false, mic: false)
        await capture("1-first-run")

        reset()
        await capture("2-ready")

        reset()
        agent.isOn = true; agent.phase = .listening; agent.dictating = true
        agent.recording = true
        agent.said = "Split the screen with Claude and Gemini"
        await capture("2-dictating")

        reset()
        agent.isOn = true; agent.phase = .acting
        agent.said = "Turning on Preview mode in Glider Fixture."
        agent.lastCost = "~$0.000412 API"
        agent.activity = ["0 ms  command received", "41 ms  control scan (38 controls)",
                          "52 ms  matched “Preview mode” checkbox", "118 ms  pressed, state verified on"]
        await capture("3-working")

        reset()
        agent.isOn = true; agent.phase = .needsYou
        agent.said = "I found one match."
        agent.pending = Agent.Pending(reason: "com.apple.mail · Click · Delete draft · delete the draft to Sam", resolve: { _ in })
        await capture("4-asking")
        await keyCheck()

        reset()
        agent.isOn = true; agent.phase = .listening
        agent.said = "8 controls in Glider Fixture Benchmark."
        agent.listedControls = [
            "1   Preview mode   ·   checkbox · off", "2   Preview limits   ·   checkbox · on",
            "3   Show annotations   ·   checkbox · off", "4   Show annotation count   ·   checkbox · off",
            "5   Project   ·   text field", "6   Author   ·   text field", "7   Save   ·   button", "8   Cancel   ·   button"]
        await capture("5-controls")

        reset()
        agent.phase = .failed("Control moved or is covered.")
        await capture("6-error")

        reset()
        keepController?.uiState.hovered = false
        agent.isOn = true; agent.phase = .listening; agent.dictating = true
        agent.replyStyle = .default
        agent.replyIsAnswer = true
        agent.reply = "**35 × 10 = 350**\n\nMultiplying any whole number by 10 simply adds a zero to the end."
        agent.replyID += 1
        await capture("7-answer")

        agent.replyStyle = ReplyStyle(
            fontSize: 20, cardWidth: 460, cardMaxHeight: 340,
            backgroundHex: "#0D2044", textHex: "#F4F9FF", accentHex: "#38BDF8",
            cornerRadius: 20, opacity: 0.94, fontDesign: "rounded", alignment: "leading", themeIndex: 1)
        await capture("8-answer-styled")
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let args = CommandLine.arguments
if args.count > 2 { app.appearance = NSAppearance(named: args[2] == "light" ? .aqua : .darkAqua) }
let outDir = URL(fileURLWithPath: args.count > 1 ? args[1] : ".")
MainActor.assumeIsolated {
    let shots = Shots(out: outDir)
    Task { @MainActor in await shots.run() }
}
app.run()
