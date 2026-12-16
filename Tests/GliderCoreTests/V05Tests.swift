import XCTest

@testable import GliderCore

final class V05Tests: XCTestCase {
    func testQuickIntent() throws {
        let on1 = try XCTUnwrap(QuickIntent("Turn on Preview mode"))
        let on2 = try XCTUnwrap(QuickIntent("Switch Preview mode on"))
        let on3 = try XCTUnwrap(QuickIntent("Check the box for Preview mode"))
        let off = try XCTUnwrap(QuickIntent("Disable Preview mode"))
        let partial = try XCTUnwrap(QuickIntent("Turn on Preview"))
        XCTAssertEqual(on1, on2)
        XCTAssertEqual(on1, on3)
        XCTAssertNotEqual(on1, off)
        XCTAssertNotEqual(on1, partial)
        XCTAssertFalse(on1.visual)

        let field = try XCTUnwrap(QuickIntent("Focus Project field"))
        XCTAssertFalse(field.visual)

        let visual = try XCTUnwrap(QuickIntent("Open drafts"))
        XCTAssertTrue(visual.visual)
        let point = try XCTUnwrap(QuickIntent("Where is the junk folder?"))
        XCTAssertTrue(point.visual)

        for rejected in [
            "hi",
            String(repeating: "a", count: 241),
            "Open Gmail inbox",
            "Switch to app Safari",
            "Enable sound then disable music",
            "Set Project field to April",
            "Fill Project with April",
            "Do some work for me",
        ] {
            XCTAssertNil(QuickIntent(rejected), rejected)
        }
    }

    func testSpeechEndpoint() {
        var ep = SpeechEndpoint()
        // Silence before any speech should not end.
        for _ in 0..<10 { XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.1, hasWords: true)) }
        XCTAssertFalse(ep.ended)

        // Invalid samples are ignored.
        XCTAssertFalse(ep.observe(power: .nan, duration: 0.1, hasWords: true))
        XCTAssertFalse(ep.observe(power: .infinity, duration: 0.1, hasWords: true))
        XCTAssertFalse(ep.observe(power: 0.01, duration: 0, hasWords: true))
        XCTAssertFalse(ep.observe(power: 0.01, duration: 0.6, hasWords: true))

        // Too little voiced time (< 0.14s) does not trigger.
        XCTAssertFalse(ep.observe(power: 0.01, duration: 0.10, hasWords: true))
        for _ in 0..<8 { XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.1, hasWords: true)) }
        XCTAssertFalse(ep.ended)

        // Reaching >= 0.14s voiced, then pausing 0.4s and resuming speech resets quiet timer.
        XCTAssertFalse(ep.observe(power: 0.01, duration: 0.10, hasWords: true))
        XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.40, hasWords: true))
        XCTAssertFalse(ep.observe(power: 0.01, duration: 0.10, hasWords: true))
        XCTAssertEqual(ep.quiet, 0.0, accuracy: 1e-9)

        // Enough quiet without words yet does not end.
        XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.40, hasWords: false))
        XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.25, hasWords: false))
        XCTAssertFalse(ep.ended)

        // Once words arrive and quiet >= 0.60s, endpoint triggers once.
        XCTAssertTrue(ep.observe(power: 0.00001, duration: 0.05, hasWords: true))
        XCTAssertTrue(ep.ended)
        XCTAssertFalse(ep.observe(power: 0.00001, duration: 0.1, hasWords: true))
    }

    func testVisionTier() {
        XCTAssertEqual(VisionTier.budget.rawValue, "gpt-6-luna")
        XCTAssertEqual(VisionTier.detail.rawValue, "gpt-6.1-terra")
        XCTAssertTrue(VisionTier.budget.needsDetail(reply: "NEED_VISUAL_DETAIL", callCount: 0))
        XCTAssertTrue(VisionTier.budget.needsDetail(reply: "  NEED_VISUAL_DETAIL\n", callCount: 0))
        XCTAssertFalse(VisionTier.budget.needsDetail(reply: "NEED_VISUAL_DETAIL", callCount: 1))
        XCTAssertFalse(VisionTier.budget.needsDetail(reply: "I need NEED_VISUAL_DETAIL", callCount: 0))
        XCTAssertFalse(VisionTier.budget.needsDetail(reply: "", callCount: 0))
        XCTAssertFalse(VisionTier.detail.needsDetail(reply: "NEED_VISUAL_DETAIL", callCount: 0))
    }

    func testDirectIntent() {
        XCTAssertEqual(DirectIntent("Switch to app Safari"), .running("Safari"))
        XCTAssertEqual(DirectIntent("Switch to app Safari."), .running("Safari"))
        XCTAssertEqual(DirectIntent("Switch to tab Inbox"), .browserTab("Inbox"))
        XCTAssertEqual(DirectIntent("Switch to browser tab Quarterly Report."), .browserTab("Quarterly Report"))
        XCTAssertEqual(DirectIntent("Reveal result 1"), .reveal(1))
        XCTAssertEqual(DirectIntent("Reveal result 12."), .reveal(12))
        XCTAssertEqual(DirectIntent("Search mail for Stripe invoice"), .mailSearch("Stripe invoice"))
        XCTAssertEqual(DirectIntent("Find in page total"), .find("total"))

        for invalid in [
            "Switch to app",
            "Switch to app.",
            "Switch to app   ",
            "Switch to tab",
            "Reveal result",
            "Reveal result 0",
            "Reveal result 31",
            "Reveal result -2",
            "Reveal result one",
            "Switch to app Safari then click Send",
            "Find in page a\nb",
            "Search mail for " + String(repeating: "x", count: 181),
        ] {
            XCTAssertEqual(DirectIntent(invalid), .invalid, invalid)
        }

        XCTAssertNil(DirectIntent("Open drafts"))
        XCTAssertNil(DirectIntent("Turn on Night Shift"))

        XCTAssertEqual(DirectIntent.exact("safari", in: ["Mail", "Safari", "Notes"]), 1)
        XCTAssertNil(DirectIntent.exact("Safari", in: ["Safari", "safari"]))
        XCTAssertNil(DirectIntent.exact("Firefox", in: ["Mail", "Safari"]))
    }

    func testV05PhrasingAndShortcuts() {
        for (input, expectedOn) in [
            ("Check the box for Preview mode", true),
            ("Uncheck the box for Preview mode", false),
            ("Check the checkbox for Preview mode", true),
            ("Uncheck the checkbox for Preview mode", false),
            ("Set Preview mode to on", true),
            ("Set the Preview mode to off", false),
            ("Set Preview mode to enabled", true),
            ("Set the Preview mode to disabled", false),
        ] {
            let req = Request(Planner.canonical(input))
            XCTAssertEqual(req?.query, "preview mode", input)
            XCTAssertEqual(req?.verb, .toggle(expectedOn), input)
        }

        XCTAssertEqual(
            Planner.chain("Check the box for Preview mode then set the Line numbers to off")?.map(\.kind),
            ["enable", "disable"])

        XCTAssertEqual(
            Shortcut("Open Gmail inbox")?.url?.absoluteString, "https://mail.google.com/mail/#inbox")
        XCTAssertEqual(
            Shortcut("Open Gmail inbox.")?.url?.absoluteString, "https://mail.google.com/mail/#inbox")
        XCTAssertEqual(
            Shortcut("Open Gmail drafts")?.url?.absoluteString, "https://mail.google.com/mail/#drafts")
        XCTAssertEqual(
            Shortcut("Open Gmail sent")?.url?.absoluteString, "https://mail.google.com/mail/#sent")
        XCTAssertEqual(
            Shortcut("Open Gmail starred")?.url?.absoluteString, "https://mail.google.com/mail/#starred")
        XCTAssertEqual(
            Shortcut("Open Google Sheets.")?.url?.absoluteString, "https://docs.google.com/spreadsheets/")
        XCTAssertEqual(
            Shortcut("Open Google Calendar")?.url?.absoluteString, "https://calendar.google.com/calendar/")
        XCTAssertEqual(
            Shortcut("Open Google Drive")?.url?.absoluteString, "https://drive.google.com/drive/my-drive")
        XCTAssertEqual(
            Shortcut("Search Drive for a/b & c")?.url?.absoluteString,
            "https://drive.google.com/drive/search?q=a%2Fb%20%26%20c")
        XCTAssertEqual(
            Shortcut("Search Google Drive for roadmap")?.url?.absoluteString,
            "https://drive.google.com/drive/search?q=roadmap")
        XCTAssertEqual(Shortcut("Next browser tab."), .tab("next browser tab"))
        XCTAssertEqual(Shortcut("Launch Notes."), .launch("Notes"))
        XCTAssertEqual(Shortcut("Go to cell C14."), .cell("C14"))

        for bad in ["Launch ../Test.", "Go to cell A0.", "Search Drive for a\nb", "Launch ..."] {
            XCTAssertEqual(Shortcut(bad), .invalid, bad)
        }
    }

    func testSessionTraceAndWavWriter() throws {
        // Redaction checks
        XCTAssertEqual(
            SessionRedactor.sanitize("Set Password field to hunter2"), "[REDACTED_SENSITIVE_FIELD_COMMAND]")
        XCTAssertEqual(
            SessionRedactor.sanitize("Use sk-proj-abcdefghijklmnop123456"), "Use [REDACTED_KEY]")
        XCTAssertEqual(SessionRedactor.sanitize("Turn on Night Shift"), "Turn on Night Shift")

        // Pre-roll ring buffer eviction
        var ring = PCMPreRollBuffer(maxBytes: 6)
        ring.append(Data([1, 2, 3, 4]))
        ring.append(Data([5, 6, 7, 8]))
        XCTAssertEqual(ring.drain(), Data([3, 4, 5, 6, 7, 8]))
        XCTAssertEqual(ring.drain(), Data())

        // WAV writer produces valid RIFF/WAVE PCM16 header and payload
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("glider-wav-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let writer = try PCM16WavWriter(url: tmp, sampleRate: 16_000, channels: 1)
        writer.append(floats: [0.0, 0.5, -0.5, 2.0, -2.0, .nan])
        let (dur, bytes) = writer.finish()
        XCTAssertEqual(bytes, 12)
        XCTAssertEqual(dur, 6.0 / 16_000.0, accuracy: 1e-6)
        let data = try Data(contentsOf: tmp)
        XCTAssertEqual(data.count, 44 + 12)
        XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(String(decoding: data[36..<40], as: UTF8.self), "data")

        // JSONL encoding ends in newline and parses back cleanly
        let line = try XCTUnwrap(TraceJSON.line(["type": "turn_end", "turn": 1, "ok": true]))
        XCTAssertEqual(line.last, 0x0A)
        let parsed = try JSONSerialization.jsonObject(with: line) as? [String: Any]
        XCTAssertEqual(parsed?["type"] as? String, "turn_end")
        XCTAssertEqual(parsed?["turn"] as? Int, 1)
    }

    func testNaturalIntentAndSpeechThreshold() throws {
        // Filler stripping & natural app/site phrases
        XCTAssertEqual(NaturalIntent("Hey Glider, can you open Chrome?"), .openApp("Google Chrome", preferScreen: false))
        XCTAssertEqual(NaturalIntent("please open settings"), .openApp("System Settings", preferScreen: true))
        XCTAssertEqual(NaturalIntent("please open settings")?.screenFirstLabel, "Settings")
        XCTAssertEqual(NaturalIntent("open the messages"), .openApp("Messages", preferScreen: true))
        XCTAssertEqual(NaturalIntent("open the messages")?.screenFirstLabel, "Messages")
        XCTAssertEqual(NaturalIntent("open Messages app"), .openApp("Messages", preferScreen: false))
        XCTAssertNil(NaturalIntent("open Messages app")?.screenFirstLabel)
        XCTAssertNil(NaturalIntent("switch to messages")?.screenFirstLabel)
        XCTAssertEqual(NaturalIntent("switch to Slack."), .openApp("Slack", preferScreen: false))
        XCTAssertEqual(NaturalIntent("switch back to Antigravity"), .openApp("Antigravity", preferScreen: false))
        XCTAssertEqual(NaturalIntent("open vs code"), .openApp("Visual Studio Code", preferScreen: false))
        XCTAssertEqual(
            NaturalIntent("go to youtube"),
            .openURL(URL(string: "https://www.youtube.com")!, label: "YouTube"))
        XCTAssertEqual(
            NaturalIntent("open github.com"),
            .openURL(URL(string: "https://github.com")!, label: "github.com"))
        XCTAssertEqual(
            NaturalIntent("search google for weather in tokyo"),
            .openURL(
                URL(string: "https://www.google.com/search?q=weather%20in%20tokyo")!,
                label: "Google search: weather in tokyo"))
        XCTAssertEqual(
            NaturalIntent("search youtube for lo-fi beats"),
            .openURL(
                URL(string: "https://www.youtube.com/results?search_query=lo-fi%20beats")!,
                label: "YouTube search: lo-fi beats"))
        XCTAssertEqual(NaturalIntent("open a new tab"), .browserNav(.newTab))
        XCTAssertEqual(NaturalIntent("go back"), .browserNav(.back))
        XCTAssertEqual(NaturalIntent("refresh the page"), .browserNav(.reload))
        XCTAssertEqual(NaturalIntent("scroll down"), .scroll(dy: 6))
        XCTAssertEqual(NaturalIntent("scroll up"), .scroll(dy: -6))
        XCTAssertEqual(NaturalIntent("copy that"), .editKey(.copy))
        XCTAssertEqual(NaturalIntent("undo"), .editKey(.undo))
        XCTAssertEqual(NaturalIntent("Hello hello"), .greeting)
        XCTAssertEqual(NaturalIntent("can you hear me?"), .greeting)
        XCTAssertEqual(NaturalIntent("testing"), .greeting)

        // Must NOT hijack compound requests, files, or UI controls
        for ignored in [
            "open Chrome and search for flights",
            "go to YouTube then play the first video",
            "open invoice.pdf",
            "open notes.txt",
            "open my drafts",
            "open drafts",
            "open the email from Maya",
            "turn on Dark appearance",
        ] {
            XCTAssertNil(NaturalIntent(ignored), ignored)
        }

        // QuickIntent excludes NaturalIntent phrases
        XCTAssertNil(QuickIntent("open Chrome"))
        XCTAssertNil(QuickIntent("go to YouTube"))

        // Custom SpeechEndpoint quietThreshold
        var fastEP = SpeechEndpoint(quietThreshold: 0.45)
        XCTAssertFalse(fastEP.observe(power: 0.01, duration: 0.20, hasWords: true))
        XCTAssertFalse(fastEP.observe(power: 0.00001, duration: 0.30, hasWords: true))
        XCTAssertTrue(fastEP.observe(power: 0.00001, duration: 0.20, hasWords: true))
        XCTAssertTrue(fastEP.ended)

        // Incomplete trailing phrases hold longer instead of cutting off mid-sentence
        XCTAssertTrue(SpeechEndpoint.isIncomplete("open the startup growth playbook chat and then type in"))
        XCTAssertTrue(SpeechEndpoint.isIncomplete("search google for"))
        XCTAssertFalse(SpeechEndpoint.isIncomplete("open Chrome"))
        XCTAssertFalse(SpeechEndpoint.isIncomplete("open startup growth playbook"))
        var holdEP = SpeechEndpoint(quietThreshold: 0.60)
        XCTAssertFalse(holdEP.observe(power: 0.01, duration: 0.30, hasWords: true, incomplete: true))
        XCTAssertFalse(holdEP.observe(power: 0.00001, duration: 0.45, hasWords: true, incomplete: true))
        XCTAssertFalse(holdEP.observe(power: 0.00001, duration: 0.45, hasWords: true, incomplete: true))
        XCTAssertFalse(holdEP.ended)
        XCTAssertFalse(holdEP.observe(power: 0.00001, duration: 0.45, hasWords: true, incomplete: true))
        XCTAssertTrue(holdEP.observe(power: 0.00001, duration: 0.20, hasWords: true, incomplete: true))
        XCTAssertTrue(holdEP.ended)
    }

    func testScreenMapBuildAndLocalMatch() {
        let ax = [
            Candidate("SAT platform", .row, CGRect(x: 40, y: 200, width: 180, height: 28)),
            Candidate("New Chat", .button, CGRect(x: 40, y: 100, width: 120, height: 28)),
        ]
        let ocr = [
            // Duplicate near same coordinate should be deduplicated in favor of AX
            Candidate("SAT platform", .label, CGRect(x: 45, y: 202, width: 170, height: 24)),
            Candidate("Downloads", .label, CGRect(x: 600, y: 300, width: 90, height: 22)),
            // Two identical labels far apart -> ambiguous
            Candidate("Open", .label, CGRect(x: 100, y: 500, width: 50, height: 20)),
            Candidate("Open", .label, CGRect(x: 500, y: 500, width: 50, height: 20)),
        ]
        let elements = ScreenMap.build(ax: ax, ocr: ocr)
        XCTAssertEqual(elements.count, 5)
        XCTAssertTrue(elements[0].fromAX)
        XCTAssertEqual(elements[0].label, "SAT platform")
        XCTAssertTrue(ScreenMap.serialize(elements).contains("1: SAT platform [row @130,214]"))

        // Conversational phrasing matches uniquely on-device
        XCTAssertEqual(
            ScreenMap.matchLocal(command: "Can you open the SAT platform folder in antigravity", in: elements)?.label,
            "SAT platform")
        XCTAssertEqual(
            ScreenMap.matchLocal(command: "Hey Glider, please click Downloads", in: elements)?.label,
            "Downloads")
        // Casual spoken lead-ins ("No can you...", "All right now...") strip cleanly
        XCTAssertEqual(ScreenMap.stripConversational("No can you open the keys"), "open the keys")
        XCTAssertEqual(ScreenMap.stripConversational("All right now go back to the main"), "go back to the main")
        let sidebar = [
            ScreenElement(id: 1, label: "Keys", role: "link", rect: CGRect(x: 40, y: 300, width: 80, height: 22), fromAX: false),
            ScreenElement(id: 2, label: "Messages", role: "link", rect: CGRect(x: 40, y: 260, width: 90, height: 22), fromAX: false),
        ]
        XCTAssertEqual(ScreenMap.matchLocal(command: "No can you open the keys", in: sidebar)?.label, "Keys")
        XCTAssertEqual(ScreenMap.matchLocal(command: "click Messages", in: sidebar)?.label, "Messages")
        // Ambiguous duplicate must return nil so AI/user clarifies
        XCTAssertNil(ScreenMap.matchLocal(command: "click Open", in: elements))
        // Multi-step request must return nil so batched AI planner handles all steps
        XCTAssertNil(ScreenMap.matchLocal(command: "click New Chat and type hello", in: elements))
    }

    func testSplitViewAndWindowTiling() {
        // Two-app split view
        XCTAssertEqual(
            NaturalIntent("split view with Chrome and Telegram"),
            .windowLayout(.split(left: "Google Chrome", right: "Telegram")))
        XCTAssertEqual(
            NaturalIntent("Hey Glider, can you split screen Antigravity and Safari?"),
            .windowLayout(.split(left: "Antigravity", right: "Safari")))
        XCTAssertEqual(
            NaturalIntent("put Chrome and Notes side by side"),
            .windowLayout(.split(left: "Google Chrome", right: "Notes")))
        XCTAssertEqual(
            NaturalIntent("open Chrome and Telegram in split view"),
            .windowLayout(.split(left: "Google Chrome", right: "Telegram")))
        XCTAssertEqual(
            NaturalIntent("put Chrome on the left and Telegram on the right"),
            .windowLayout(.split(left: "Google Chrome", right: "Telegram")))
        XCTAssertEqual(
            NaturalIntent("put Telegram on the right and Chrome on the left"),
            .windowLayout(.split(left: "Google Chrome", right: "Telegram")))
        XCTAssertEqual(
            NaturalIntent("put this on the left and Safari on the right"),
            .windowLayout(.split(left: nil, right: "Safari")))

        // One-app & zero-app split view
        XCTAssertEqual(
            NaturalIntent("split view with Telegram"),
            .windowLayout(.split(left: nil, right: "Telegram")))
        XCTAssertEqual(
            NaturalIntent("open Safari side by side"),
            .windowLayout(.split(left: nil, right: "Safari")))
        XCTAssertEqual(
            NaturalIntent("split view"),
            .windowLayout(.split(left: nil, right: nil)))
        XCTAssertEqual(
            NaturalIntent("split screen"),
            .windowLayout(.split(left: nil, right: nil)))
        XCTAssertEqual(
            NaturalIntent("put them side by side"),
            .windowLayout(.split(left: nil, right: nil)))

        // Single-window tiling, maximize, center, swap
        XCTAssertEqual(NaturalIntent("snap left"), .windowLayout(.tile(.left, app: nil)))
        XCTAssertEqual(NaturalIntent("move this to the left"), .windowLayout(.tile(.left, app: nil)))
        XCTAssertEqual(NaturalIntent("left half"), .windowLayout(.tile(.left, app: nil)))
        XCTAssertEqual(NaturalIntent("move this to the right"), .windowLayout(.tile(.right, app: nil)))
        XCTAssertEqual(NaturalIntent("right half"), .windowLayout(.tile(.right, app: nil)))
        XCTAssertEqual(NaturalIntent("top half"), .windowLayout(.tile(.top, app: nil)))
        XCTAssertEqual(NaturalIntent("bottom half"), .windowLayout(.tile(.bottom, app: nil)))
        XCTAssertEqual(NaturalIntent("maximize"), .windowLayout(.tile(.maximize, app: nil)))
        XCTAssertEqual(NaturalIntent("fill the screen"), .windowLayout(.tile(.maximize, app: nil)))
        XCTAssertEqual(NaturalIntent("center window"), .windowLayout(.tile(.center, app: nil)))
        XCTAssertEqual(NaturalIntent("swap sides"), .windowLayout(.swapSides))
        XCTAssertEqual(NaturalIntent("swap windows"), .windowLayout(.swapSides))

        // Named-app single-window tiling
        XCTAssertEqual(NaturalIntent("put Chrome on the left"), .windowLayout(.tile(.left, app: "Google Chrome")))
        XCTAssertEqual(NaturalIntent("move Telegram to the right"), .windowLayout(.tile(.right, app: "Telegram")))
        XCTAssertEqual(NaturalIntent("maximize Safari"), .windowLayout(.tile(.maximize, app: "Safari")))

        // Must NOT hijack unrelated commands
        for ignored in [
            "move cursor left",
            "click the split button",
            "split the bill",
            "open Chrome and search for flights",
            "put Chrome on the left and search for weather",
            "split view with Chrome and Telegram then type hello",
        ] {
            XCTAssertNil(NaturalIntent(ignored), ignored)
        }
    }
}
