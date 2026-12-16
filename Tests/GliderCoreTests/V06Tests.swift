import XCTest
@testable import GliderCore

final class V06Tests: XCTestCase {
    func testSpokenSplits() {
        let cases = [
            ("split the screen with Claude and Gemini", "Claude", "Antigravity"),
            ("I told you to split the screen on the left side Gemini on the right side Claude", "Antigravity", "Claude"),
            ("split screen with Telegram and Antigravity", "Telegram", "Antigravity"),
            ("split screen with Telegram Claude", "Telegram", "Claude"),
            ("split screen Telegram on left cloud on the right hand", "Telegram", "Claude"),
            ("split screen on the right Safari and on the left Google Chrome", "Google Chrome", "Safari"),
            ("split screen Microsoft Excel Visual Studio Code", "Microsoft Excel", "Visual Studio Code"),
            ("Split view with Gemini and Notes", "Antigravity", "Notes")
        ]
        for (text, left, right) in cases {
            XCTAssertEqual(NaturalIntent(text), .windowLayout(.split(left: left,right: right)), text)
        }
        XCTAssertEqual(NaturalIntent("open Gemini"), .openApp("Antigravity"))
        XCTAssertNil(NaturalIntent("open cloud"))
        XCTAssertNil(NaturalIntent("split screen with Mail and Contacts then write hello"))
        XCTAssertNil(NaturalIntent("split screen on the left Mail on the left Notes"))
    }

    func testCorrectionsOnlyForUniqueKnownSwitches() throws {
        let items = ["Preview mode", "Preview limits"].map { Candidate($0, .toggle, .zero) }
        let fix = try XCTUnwrap(ToggleCorrection("Turn off preview mode no preview limits"))
        XCTAssertEqual(fix.resolve(items), "turn off preview limits")
        XCTAssertNil(fix.resolve(items + [items[1]]))
        XCTAssertNil(fix.resolve([items[1]]))
        XCTAssertNil(ToggleCorrection("type turn off preview mode no preview limits"))
        XCTAssertNil(ToggleCorrection("turn on a no b then send"))
        XCTAssertNil(ToggleCorrection("turn on preview mode no"))
        XCTAssertTrue(SpeechEndpoint.isIncomplete("Please turn off"))
        XCTAssertTrue(SpeechEndpoint.isIncomplete("turn on Preview mode no"))
        XCTAssertFalse(SpeechEndpoint.isIncomplete("turn on Preview mode"))
    }

    func testShortlistAndExactTarget() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let elements = (1...90).map { i in
            ScreenElement(id: i, label: i == 89 ? "Keys" : "Control \(i)", role: "link",
                          rect: CGRect(x: i == 90 ? 1000 : 10, y: i, width: 60, height: 20), fromAX: true)
        }
        let picks = ScreenMap.shortlist(elements, command: "open keys", bounds: bounds)
        XCTAssertEqual(picks.count, 48)
        XCTAssertEqual(picks.first?.id, 89)
        XCTAssertFalse(picks.contains { $0.id == 90 })
        XCTAssertNil(ScreenMap.matchLocal(command: "open Control 1", in: Array(elements.dropFirst())))
        XCTAssertNil(ScreenMap.matchLocal(command: "click Control 11", in: elements + [elements[10]]))
        XCTAssertEqual(ScreenMap.matchLocal(command: "go back to the keys", in: elements)?.id, 89)
    }

    func testSwitchInflectionDoesNotOverrideALiteralMatch() throws {
        let request = try XCTUnwrap(Request("Enable showing annotations"))
        let items = [Candidate("Show annotations", .toggle, .zero), Candidate("Show annotation count", .toggle, .zero)]
        XCTAssertEqual(request.matches(items), [0])
        XCTAssertEqual(request.matches(items + [Candidate("Showing annotations", .toggle, .zero)]), [2])
        XCTAssertTrue(request.matches([Candidate("Show annotations", .button, .zero)]).isEmpty)
    }

    func testGeometryRequiresPositionAndSize() {
        let desired = CGRect(x: 720, y: 25, width: 720, height: 875)
        XCTAssertTrue(LayoutCheck.matches(desired.offsetBy(dx: 1, dy: -1), desired))
        XCTAssertFalse(LayoutCheck.matches(desired.offsetBy(dx: -720, dy: 0), desired))
        XCTAssertFalse(LayoutCheck.matches(desired.insetBy(dx: 16, dy: 4), desired))
        XCTAssertFalse(LayoutCheck.matches(nil, desired))
    }

    func testExtendedNaturalNavAndSplitViewShortlist() {
        XCTAssertEqual(NaturalIntent("close this tab"), .browserNav(.closeTab))
        XCTAssertEqual(NaturalIntent("reopen closed tab"), .browserNav(.reopenTab))
        XCTAssertEqual(NaturalIntent("focus address bar"), .browserNav(.addressBar))
        XCTAssertEqual(NaturalIntent("zoom in"), .browserNav(.zoomIn))
        XCTAssertEqual(NaturalIntent("zoom out"), .browserNav(.zoomOut))
        XCTAssertEqual(NaturalIntent("reset zoom"), .browserNav(.resetZoom))
        XCTAssertEqual(NaturalIntent("scroll to top"), .scroll(dy: -20))
        XCTAssertEqual(NaturalIntent("scroll to bottom"), .scroll(dy: 20))
        XCTAssertEqual(NaturalIntent("minimize window"), .windowLayout(.minimize(app: nil)))
        XCTAssertEqual(NaturalIntent("minimize Telegram"), .windowLayout(.minimize(app: "Telegram")))

        // Split-view shortlist keeps visible sibling-window targets while still boosting focused window & input fields.
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rightHalf = CGRect(x: 720, y: 0, width: 720, height: 900)
        let items = [
            ScreenElement(id: 1, label: "Azizbek Karimjanov", role: "text", rect: CGRect(x: 60, y: 180, width: 140, height: 22), fromAX: false),
            ScreenElement(id: 2, label: "Write a message...", role: "field", rect: CGRect(x: 320, y: 820, width: 300, height: 34), fromAX: true),
            ScreenElement(id: 3, label: "Settings", role: "button", rect: CGRect(x: 800, y: 100, width: 90, height: 28), fromAX: true),
        ]
        let picks = ScreenMap.shortlist(items, command: "text Azizbek saying hello", bounds: display, focusBounds: rightHalf)
        XCTAssertEqual(picks.first?.id, 1)
        XCTAssertEqual(picks[1].id, 2)
    }

    func testSession165Regressions() {
        // In-tab URL navigation ("Open YouTube in the tab" must not spawn a duplicate tab)
        XCTAssertEqual(
            NaturalIntent("Open YouTube in the tab"),
            .openURL(URL(string: "https://www.youtube.com")!, label: "YouTube", inCurrentTab: true))
        XCTAssertEqual(
            NaturalIntent("open github.com in this tab"),
            .openURL(URL(string: "https://github.com")!, label: "github.com", inCurrentTab: true))

        // Natural fuzzy browser tab switching ("Switch to the cobble tab" -> Cobalt video tab)
        XCTAssertEqual(NaturalIntent("Switch to the cobble tab"), .switchTab("cobble"))
        XCTAssertEqual(NaturalIntent("open the YouTube tab"), .switchTab("YouTube"))
        XCTAssertEqual(NaturalIntent("go back to the GitHub tab"), .switchTab("GitHub"))
        XCTAssertEqual(
            NaturalIntent.matchTab(
                query: "cobble",
                in: ["Start Page", "2026 Chevrolet Cobalt 1.5 AT - POV TEST DRIVE - YouTube", "Claude"]),
            1)
        XCTAssertEqual(
            NaturalIntent.matchTab(query: "youtube", in: ["GitHub", "YouTube", "Gmail"]),
            1)

        // Real spoken window & navigation edge cases from session-20261216-184922
        XCTAssertEqual(NaturalIntent("Make Telegram full screen"), .windowLayout(.tile(.maximize, app: "Telegram")))
        XCTAssertEqual(NaturalIntent("Telegram full screen"), .windowLayout(.tile(.maximize, app: "Telegram")))
        XCTAssertEqual(NaturalIntent("Make it full screen"), .windowLayout(.tile(.maximize, app: nil)))
        XCTAssertEqual(NaturalIntent("Oh split screen with Claude"), .windowLayout(.split(left: nil, right: "Claude")))
        XCTAssertEqual(NaturalIntent("split screen with the Claude code"), .windowLayout(.split(left: nil, right: "Claude")))
        XCTAssertEqual(NaturalIntent("Go back to the previous YouTube page"), .browserNav(.back))

        // Incomplete split command must never try to launch an app called "with"
        XCTAssertNil(NaturalIntent("split screen with"))
        XCTAssertNil(NaturalIntent("split view with"))

        // Adaptive noise-floor VAD: must detect end of speech even with ambient fan/room hum (~0.0003)
        var noisyEP = SpeechEndpoint(quietThreshold: 0.46)
        // Spoken command ("Open Telegram") at realistic laptop mic power (~0.020)
        for _ in 0..<6 { XCTAssertFalse(noisyEP.observe(power: 0.020, duration: 0.1, hasWords: true)) }
        // Room hum (~0.00030) stays well above old hardcoded 0.00008, but is < 4.5% of speech peak
        for _ in 0..<4 { XCTAssertFalse(noisyEP.observe(power: 0.00030, duration: 0.1, hasWords: true)) }
        XCTAssertTrue(noisyEP.observe(power: 0.00030, duration: 0.1, hasWords: true))
        XCTAssertTrue(noisyEP.ended)

        // Half-screen split phrasings (including Apple Speech "house/health screen" mishearings)
        XCTAssertEqual(
            NaturalIntent("Half screen Telegram half screen Claude"),
            .windowLayout(.split(left: "Telegram", right: "Claude")))
        XCTAssertEqual(
            NaturalIntent("Half screen telegram house screen cloud"),
            .windowLayout(.split(left: "Telegram", right: "Claude")))
        XCTAssertEqual(
            NaturalIntent("House screen telegram house screen Claude"),
            .windowLayout(.split(left: "Telegram", right: "Claude")))
        XCTAssertEqual(
            NaturalIntent("house screen telegram health screen Claude"),
            .windowLayout(.split(left: "Telegram", right: "Claude")))
        XCTAssertEqual(
            NaturalIntent("half screen Telegram"),
            .windowLayout(.tile(.left, app: "Telegram")))

        // YouTube shortlist: video title must outrank "Go to channel ..." avatar button
        let ytItems = [
            ScreenElement(id: 1, label: "Go to channel GMHikaru", role: "button", rect: CGRect(x: 200, y: 406, width: 36, height: 36), fromAX: true),
            ScreenElement(id: 2, label: "Hikaru Wins Insane Endgame 14 minutes", role: "link", rect: CGRect(x: 240, y: 380, width: 240, height: 40), fromAX: false),
        ]
        let ytPicks = ScreenMap.shortlist(ytItems, command: "open the video with Hikaru", bounds: CGRect(x: 0, y: 0, width: 1440, height: 900))
        XCTAssertEqual(ytPicks.first?.id, 2)
    }

    func testStreamingClauseSplitterAndSkydiveFeatures() {
        // 1. Live partial streaming emits safe leading actions BEFORE the user finishes speaking
        var splitter = StreamingClauseSplitter()
        XCTAssertEqual(splitter.consumePartial("open safari"), [])
        XCTAssertEqual(splitter.consumePartial("open safari open"), [])
        XCTAssertEqual(splitter.consumePartial("open safari open youtube"), ["open safari"])
        XCTAssertEqual(splitter.consumePartial("open safari open youtube and search for"), ["open youtube"])
        XCTAssertEqual(splitter.finish("open safari open youtube and search for cats"), ["search for cats"])

        // 2. Guardrails: never cut two-app split screen, multi-word app names, or self-corrections
        var guardSplitter = StreamingClauseSplitter()
        XCTAssertEqual(guardSplitter.consumePartial("split screen with Chrome and Telegram"), [])
        XCTAssertEqual(guardSplitter.finish("split screen with Chrome and Telegram"), ["split screen with Chrome and Telegram"])

        var multiWordSplitter = StreamingClauseSplitter()
        XCTAssertEqual(multiWordSplitter.consumePartial("open google chrome and search"), [])
        XCTAssertEqual(multiWordSplitter.consumePartial("open google chrome and search weather"), ["open google chrome"])
        XCTAssertEqual(multiWordSplitter.finish("open google chrome and search weather"), ["search weather"])

        var correctionSplitter = StreamingClauseSplitter()
        XCTAssertEqual(correctionSplitter.consumePartial("open safari no actually telegram"), [])
        XCTAssertEqual(correctionSplitter.finish("open safari no actually telegram"), ["open safari no actually telegram"])

        var thenAfterSplit = StreamingClauseSplitter()
        XCTAssertEqual(
            thenAfterSplit.finish("split screen with Mail and Notes then write hello"),
            ["split screen with Mail and Notes", "write hello"])

        // 3. Hardware media & volume controls (English + Russian)
        XCTAssertEqual(NaturalIntent("pause it"), .media(.playPause))
        XCTAssertEqual(NaturalIntent("put it on pause"), .media(.playPause))
        XCTAssertEqual(NaturalIntent("turn up the volume"), .media(.volumeUp))
        XCTAssertEqual(NaturalIntent("make it quieter"), .media(.volumeDown))
        XCTAssertEqual(NaturalIntent("mute"), .media(.mute))
        XCTAssertEqual(NaturalIntent("next song"), .media(.nextTrack))
        XCTAssertEqual(NaturalIntent("поставь на паузу"), .media(.playPause))
        XCTAssertEqual(NaturalIntent("сделай громче"), .media(.volumeUp))
        XCTAssertEqual(NaturalIntent("выключи звук"), .media(.mute))

        // 4. One-shot YouTube auto-play (English + Russian)
        XCTAssertEqual(NaturalIntent("play music from A Star Is Born"), .playYouTube(query: "A Star Is Born"))
        XCTAssertEqual(NaturalIntent("play lo-fi beats on YouTube"), .playYouTube(query: "lo-fi beats"))
        XCTAssertEqual(NaturalIntent("включи музыку из фильма A Star Is Born"), .playYouTube(query: "A Star Is Born"))

        // 5. Multilingual / Russian natural commands & browser alias
        XCTAssertEqual(NaturalIntent("open the browser"), .openApp("Browser"))
        XCTAssertEqual(NaturalIntent("открой браузер"), .openApp("Browser"))
        XCTAssertEqual(NaturalIntent("открой телеграм"), .openApp("Telegram"))
        XCTAssertEqual(NaturalIntent("новая вкладка"), .browserNav(.newTab))
        XCTAssertEqual(
            NaturalIntent("раздели экран телеграм и клод"),
            .windowLayout(.split(left: "Telegram", right: "Claude")))
    }

    func testLiveTranslationDictationAndInlineActions() {
        // 1. Single-utterance inline language switching (the WhatsApp Skydive demo flow)
        XCTAssertTrue(DictationComposer.hasInlineDirective(
            "Type I am testing Glider right now, now continue in Russian how are you doing, now continue in Arabic see you tomorrow"))
        XCTAssertEqual(
            DictationComposer.parseFocused(
                "Type I am testing Glider right now, now continue in Russian how are you, now continue in Arabic see you soon",
                activeLanguage: nil),
            .compose(
                instruction: "Type I am testing Glider right now, now continue in Russian how are you, now continue in Arabic see you soon",
                preferredLanguage: nil))

        // 2. Multi-turn language switches inside a focused chat box
        XCTAssertEqual(
            DictationComposer.parseFocused("Now continue in Russian", activeLanguage: nil),
            .setLanguage("Russian"))
        XCTAssertEqual(
            DictationComposer.parseFocused("Now continue in Russian, it works really fast", activeLanguage: nil),
            .compose(instruction: "continue in Russian, it works really fast", preferredLanguage: "Russian"))
        XCTAssertEqual(
            DictationComposer.parseFocused("Now continue in Arabic, see you tomorrow", activeLanguage: "Russian"),
            .compose(instruction: "continue in Arabic, see you tomorrow", preferredLanguage: "Arabic"))
        XCTAssertEqual(
            DictationComposer.parseFocused("Back to English", activeLanguage: "Arabic"),
            .setLanguage(nil))

        // 3. Continuing in active target language without repeating "in Russian" — while NOT stealing Mac commands
        XCTAssertEqual(
            DictationComposer.parseFocused("let's grab coffee at 5", activeLanguage: "Russian"),
            .compose(instruction: "let's grab coffee at 5", preferredLanguage: "Russian"))
        XCTAssertNil(DictationComposer.parseFocused("open Safari", activeLanguage: "Russian"))
        XCTAssertNil(DictationComposer.parseFocused("pause it", activeLanguage: "Russian"))
        XCTAssertNil(DictationComposer.parseFocused("what time is it?", activeLanguage: "Russian"))

        // 4. Inline editing actions & draft rewrites
        XCTAssertEqual(DictationComposer.parseFocused("send it", activeLanguage: "Arabic"), .send)
        XCTAssertEqual(DictationComposer.parseFocused("new line", activeLanguage: nil), .newLine)
        XCTAssertEqual(DictationComposer.parseFocused("delete last word", activeLanguage: nil), .deleteLastWord)
        XCTAssertEqual(DictationComposer.parseFocused("clear all", activeLanguage: nil), .clearField)
        XCTAssertEqual(
            DictationComposer.parseFocused("make it more formal", activeLanguage: nil),
            .compose(instruction: "make it more formal", preferredLanguage: nil))

        // 5. Named recipient commands ("reply to Alex in WhatsApp...") must defer to ScreenMap first
        XCTAssertNil(DictationComposer.parseFocused(
            "Reply to Alex in WhatsApp: I'm testing Glider, now continue in Russian how are you",
            activeLanguage: nil))

        // 6. Chat app Shift+Return detection
        XCTAssertTrue(DictationComposer.isChatApp(bundleID: "net.whatsapp.WhatsApp"))
        XCTAssertTrue(DictationComposer.isChatApp(bundleID: "ru.keepcoder.Telegram"))
        XCTAssertFalse(DictationComposer.isChatApp(bundleID: "com.apple.Notes"))

        // 7. JSON plan parsing (including Cyrillic + Arabic Unicode + inline actions)
        let rawJSON = """
        {"steps":[{"type":"insert","text":"I'm testing Glider. Как дела?"},{"type":"new_line"},{"type":"insert","text":"أراك غداً"},{"type":"send"}],"active_language":null}
        """
        let plan = DictationPlan.parse(json: rawJSON)
        XCTAssertEqual(plan, DictationPlan(
            steps: [.insert("I'm testing Glider. Как дела?"), .newLine, .insert("أراك غداً"), .send],
            activeLanguage: nil))
    }

    func testChatQuestionDetectionAndVoiceReplyRedesign() throws {
        // 1. Direct ChatGPT-style questions (no screen capture needed, including spoken without '?')
        let mathQ = try XCTUnwrap(ChatQuestionDetector.detect("Hey Glider, can you help me find the solution for 35×10"))
        XCTAssertFalse(mathQ.needsScreenContext)
        XCTAssertTrue(mathQ.query.lowercased().contains("35×10"))

        let strippedMathQ = try XCTUnwrap(ChatQuestionDetector.detect("find the solution for 35 times 10"))
        XCTAssertFalse(strippedMathQ.needsScreenContext)

        let misheardWakeQ = try XCTUnwrap(ChatQuestionDetector.detect("Egg Glider can you help me find the solution for 35 times 10"))
        XCTAssertFalse(misheardWakeQ.needsScreenContext)

        // Forgiving wake-word matching for real Apple Speech mishearings
        let pigWake = WakeWordMatcher.strip("Pig glider can you hear me")
        XCTAssertTrue(pigWake.matched)
        XCTAssertEqual(pigWake.command, "can you hear me")

        let eggWake = WakeWordMatcher.strip("Egg Glider can you hear me")
        XCTAssertTrue(eggWake.matched)
        XCTAssertEqual(eggWake.command, "can you hear me")

        let sliderWake = WakeWordMatcher.strip("Hey slider, what is 35 times 10")
        XCTAssertTrue(sliderWake.matched)
        XCTAssertEqual(sliderWake.command, "what is 35 times 10")

        let noWake = WakeWordMatcher.strip("Can you hear me")
        XCTAssertFalse(noWake.matched)

        let screenQ = try XCTUnwrap(ChatQuestionDetector.detect("Hey Glider, summarize this page"))
        XCTAssertTrue(screenQ.needsScreenContext)

        // Mac control commands must NOT be hijacked as chat questions
        XCTAssertNil(ChatQuestionDetector.detect("Hey Glider, open Safari"))
        XCTAssertNil(ChatQuestionDetector.detect("Split screen with Chrome and Telegram"))
        XCTAssertNil(ChatQuestionDetector.detect("Type hello into WhatsApp"))

        // 2. Voice reply redesign: "make your output a little bit bigger and in different color"
        let action = ReplyStyleCommand.parse(
            "make your output a little bit bigger and in different color",
            current: .default,
            hasVisibleReply: true)
        guard case .apply(let styled) = action else {
            return XCTFail("Expected .apply for size + different color, got \(String(describing: action))")
        }
        XCTAssertGreaterThan(styled.fontSize, ReplyStyle.default.fontSize)
        XCTAssertGreaterThan(styled.cardWidth, ReplyStyle.default.cardWidth)
        XCTAssertNotEqual(styled.backgroundHex, ReplyStyle.default.backgroundHex)

        // 3. Explicit color + text color + dismiss + reset + creative AI redesign
        let lightAction = ReplyStyleCommand.parse("make the reply white background", current: .default, hasVisibleReply: true)
        guard case .apply(let lightStyle) = lightAction else { return XCTFail("Expected light theme") }
        XCTAssertTrue(lightStyle.isLightBackground)
        XCTAssertEqual(lightStyle.textHex, "#14171F")

        let yellowText = ReplyStyleCommand.parse("make the text yellow", current: .default, hasVisibleReply: true)
        guard case .apply(let yStyle) = yellowText else { return XCTFail("Expected yellow text") }
        XCTAssertEqual(yStyle.textHex, "#FDE047")

        XCTAssertEqual(ReplyStyleCommand.parse("close reply", current: .default, hasVisibleReply: true), .dismiss)
        XCTAssertEqual(ReplyStyleCommand.parse("reset reply style", current: styled, hasVisibleReply: true), .reset)

        let aiAction = ReplyStyleCommand.parse("redesign your output to look like a retro cyberpunk hud", current: .default, hasVisibleReply: true)
        if case .aiRedesign = aiAction {} else { XCTFail("Expected .aiRedesign") }

        // JSON patch merge
        let patched = try XCTUnwrap(ReplyStyle.default.applyingJSON("{\"font_size\":22,\"background_hex\":\"#0B2C24\",\"text_hex\":\"#F0FFF9\"}"))
        XCTAssertEqual(patched.fontSize, 22)
        XCTAssertEqual(patched.backgroundHex, "#0B2C24")
        XCTAssertEqual(patched.textHex, "#F0FFF9")
    }
}
