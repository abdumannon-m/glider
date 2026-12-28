import XCTest

@testable import GliderCore

/// The AI model can call Glider's instant actions, so an unfamiliar request needs fewer thinking rounds.
final class ModelToolTests: XCTestCase {
    func testWholeJobsInOneCall() {
        XCTAssertEqual(
            ModelTools.intent("web_search", ["query": "desk lamps", "site": "amazon"]),
            .search("desk lamps", site: SearchSite.named("amazon")))
        XCTAssertEqual(ModelTools.intent("web_search", ["query": "desk lamps"]), .search("desk lamps", site: SearchSite.named("google")))
        XCTAssertEqual(ModelTools.intent("play_video", ["query": "lo-fi beats"]), .playYouTube(query: "lo-fi beats"))
        XCTAssertEqual(ModelTools.intent("browser", ["action": "new_tab"]), .browserNav(.newTab))
        XCTAssertEqual(ModelTools.intent("browser", ["action": "switch_tab", "tab": "pricing"]), .switchTab("pricing"))
        XCTAssertEqual(ModelTools.intent("media", ["action": "next_track"]), .media(.nextTrack))
    }

    func testUnusableCallsAreRejected() {
        XCTAssertNil(ModelTools.intent("web_search", ["query": "  "]))
        XCTAssertNil(ModelTools.intent("browser", ["action": "switch_tab"]))
        XCTAssertNil(ModelTools.intent("browser", ["action": "format_disk"]))
        XCTAssertNil(ModelTools.intent("delete_everything", [:]))
        XCTAssertNil(ModelTools.intent("play_video", ["query": String(repeating: "x", count: 400)]))
    }

    func testEveryAdvertisedActionWorks() {
        for name in ModelTools.browserActions where name != "switch_tab" {
            XCTAssertNotNil(ModelTools.intent("browser", ["action": name]), name)
        }
        for name in ModelTools.mediaActions { XCTAssertNotNil(ModelTools.intent("media", ["action": name]), name) }
    }

    /// Runs a reply's calls in order and returns those that may act before Glider looks at the screen again.
    private func allowed(_ calls: [(tool: String, intent: NaturalIntent?)]) -> [String] {
        var batch = ModelTools.Batch()
        var ran: [String] = []
        for call in calls {
            guard batch.allows(call.tool) else { break }
            ran.append(call.tool)
            if let intent = call.intent { batch.finished(intent) }
        }
        return ran
    }

    func testBatchGoesOnWhenTheNextStepDoesNotNeedTheOldScreen() {
        XCTAssertEqual(
            allowed([("open_app", .openApp("Notes")), ("press_keys", nil), ("type_text", nil)]),
            ["open_app", "press_keys", "type_text"])
        XCTAssertEqual(
            allowed([("browser", .browserNav(.newTab)), ("web_search", .search("a", site: SearchSite.named("google")))]),
            ["browser", "web_search"])
        XCTAssertEqual(allowed([("media", .media(.volumeUp)), ("click_element", nil)]), ["media", "click_element"])
        XCTAssertEqual(allowed([("click_element", nil), ("type_text", nil)]), ["click_element", "type_text"])
    }

    func testAnOldPositionIsNeverClickedLaterInTheBatch() {
        // The keys in between do not make the old list valid again.
        XCTAssertEqual(
            allowed([("open_app", .openApp("Notes")), ("press_keys", nil), ("click_element", nil)]), ["open_app", "press_keys"])
        XCTAssertEqual(
            allowed([("open_app", .openApp("Notes")), ("media", .media(.mute)), ("point_at_element", nil)]), ["open_app", "media"])
        XCTAssertEqual(allowed([("scroll", .scroll(dy: 5)), ("click_element", nil)]), ["scroll"])
    }

    func testALoadingPageHasNothingToTypeInto() {
        let page = NaturalIntent.openURL(URL(string: "https://example.com")!, label: "")
        XCTAssertEqual(allowed([("open_url", page), ("type_text", nil)]), ["open_url"])
        XCTAssertEqual(allowed([("open_url", page), ("media", .media(.mute)), ("press_keys", nil)]), ["open_url", "media"])
        XCTAssertEqual(allowed([("open_url", page), ("open_app", .openApp("Notes")), ("type_text", nil)]), ["open_url", "open_app", "type_text"])
    }

    // MARK: Private mode

    func testPrivateModeKeepsToTheLockedApp() {
        let url = URL(string: "https://example.com")!
        let leaving: [NaturalIntent] = [
            .openApp("Safari"), .openURL(url, label: ""), .playYouTube(query: "a"), .browserNav(.newTab), .closeApp("Music", quit: true),
            .windowLayout(.split(left: "Notes", right: "Safari")), .windowLayout(.tile(.maximize, app: "Safari")),
        ]
        for intent in leaving { XCTAssertTrue(intent.leavesApp("Notes", isBrowser: false), "\(intent)") }
        let staying: [NaturalIntent] = [
            .openApp("notes"), .scroll(dy: 3), .media(.mute), .closeApp("Notes", quit: false), .windowLayout(.tile(.maximize, app: nil)),
        ]
        for intent in staying { XCTAssertFalse(intent.leavesApp("Notes", isBrowser: false), "\(intent)") }
    }

    func testPrivateModeLockedToABrowserMayBrowse() {
        let url = URL(string: "https://example.com")!
        XCTAssertFalse(NaturalIntent.openURL(url, label: "").leavesApp("Safari", isBrowser: true))
        XCTAssertFalse(NaturalIntent.browserNav(.newTab).leavesApp("Safari", isBrowser: true))
        XCTAssertTrue(NaturalIntent.openApp("Google Chrome").leavesApp("Safari", isBrowser: true))
    }

    func testShortListKeepsMoreOfTheScreenWhenNoWordMatches() {
        let items = (1...120).map {
            ScreenElement(
                id: $0, label: "Item \($0)", role: "button", rect: CGRect(x: 0, y: CGFloat($0) * 10, width: 50, height: 10),
                fromAX: true)
        }
        XCTAssertEqual(ScreenMap.shortlist(items, command: "do my taxes", bounds: nil).count, 90)
        // A matching word means the right item is already near the top.
        XCTAssertEqual(ScreenMap.shortlist(items, command: "press item 7", bounds: nil).count, 48)
    }
}
