import Foundation
import GliderCore

@main struct AppleProbe {
    static func main() async throws {
        // Each row names a referent by function. -1 means there is no matching control.
        let unseen = CommandLine.arguments.contains("--unseen")
        let labels = unseen ? [
            "Show file extensions", "Automatically check spelling", "Mirror display", "Shake to undo",
            "Block pop-ups", "Keep screen awake", "Hide read messages", "Noise cancellation",
            "Show battery percentage", "Sync bookmarks", "Auto-brightness", "Show rulers"
        ] : [
            "Dark appearance", "Mute microphone", "Show sidebar", "Bluetooth", "Wi-Fi", "Show grid lines",
            "Live captions", "Wrap text", "Hide alerts", "Auto save", "Reduce motion", "Show bookmarks",
        ]
        let items = labels.map { Candidate($0, .toggle, .zero, state: false) }
        let tests: [(String, Int)] = unseen ? [
            ("display filename suffixes",0), ("automatic spell checking",1), ("duplicate my screen",2),
            ("reverse edits by shaking",3), ("prevent popup windows",4), ("stop display sleep",5),
            ("unread mail only",6), ("background noise suppression",7), ("remaining charge as a percent",8),
            ("keep favorites synchronized",9), ("adaptive screen brightness",10), ("measurement guides",11),
            ("block tracking cookies",-1), ("check grammar",-1), ("hide files",-1), ("reader mode",-1),
            ("sync passwords",-1), ("battery saver",-1), ("show screen time",-1), ("increase contrast",-1)
        ] : [
            ("night theme", 0), ("silence my mic", 1), ("navigation pane", 2), ("wireless accessories", 3),
            ("wireless internet", 4), ("cell borders", 5), ("real time subtitles", 6),
            ("multiline wrapping", 7),
            ("silence notifications", 8), ("automatic saving", 9), ("fewer animations", 10),
            ("favorites bar", 11),
            ("location services", -1), ("airplane mode", -1), ("autocorrect", -1), ("low power mode", -1),
            ("camera access", -1), ("VPN", -1), ("screen recording", -1), ("spell check", -1),
        ]
        print("request,expected,rule_only,apple,ms,error")
        for (query, target) in tests {
            let req = Request("Enable " + query)!
            let direct = req.matches(items)
            let choice = Decision([req], items: items, lists: [Planner.ranked(req, in: items)])
            let start = ProcessInfo.processInfo.systemUptime
            var id = -1
            var failed = false
            do { id = try await choice.local()?.first ?? -1 } catch { failed = true }
            let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
            print("\(query),\(target),\(direct.first ?? -1),\(id),\(elapsed),\(failed ? 1:0)")
        }
    }
}
