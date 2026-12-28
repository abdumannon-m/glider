import XCTest

@testable import GliderCore

final class WebCommandTests: XCTestCase {
    private func site(_ id: String) -> SearchSite { SearchSite.named(id)! }

    // MARK: Search

    func testSearchNamesItsSite() {
        XCTAssertEqual(NaturalIntent("search YouTube for rocket launches"), NaturalIntent("search youtube for rocket launches"))
        XCTAssertEqual(NaturalIntent("search for desk lamps on Amazon"), .search("desk lamps", site: site("amazon")))
        XCTAssertEqual(NaturalIntent("search Wikipedia for black holes"), .search("black holes", site: site("wikipedia")))
        XCTAssertEqual(NaturalIntent("look up black holes on Wikipedia"), .search("black holes", site: site("wikipedia")))
        XCTAssertEqual(NaturalIntent("find songs from Interstellar"), .search("Interstellar songs", site: site("youtube")))
        XCTAssertEqual(NaturalIntent("search for salt and pepper on Google"), .search("salt and pepper", site: site("google")))
    }

    func testPlainSearchLeavesTheSiteOpen() {
        XCTAssertEqual(NaturalIntent("search for rocket launches"), .search("rocket launches", site: nil))
        XCTAssertEqual(NaturalIntent("search hiking boots"), .search("hiking boots", site: nil))
    }

    func testSearchInsideAnAppIsLeftToTheScreen() {
        for phrase in [
            "search for it", "search for this", "search for a channel in Telegram", "search for Anna in the chat",
            "search files for invoice", "search mail for invoice", "find the settings button",
        ] {
            XCTAssertNil(NaturalIntent(phrase), phrase)
        }
    }

    func testSearchURLsAreEncoded() {
        XCTAssertEqual(
            site("google").url(for: "salt & pepper + 50%")?.absoluteString,
            "https://www.google.com/search?q=salt%20%26%20pepper%20%2B%2050%25")
        for s in SearchSite.all { XCTAssertEqual(s.url(for: "a b")?.scheme, "https", s.id) }
    }

    func testPlainSearchUsesThePageInFront() {
        let search = NaturalIntent.search("rockets", site: nil)
        let youtube = PageContext(url: URL(string: "https://www.youtube.com/watch?v=abc"), isBlank: false)
        XCTAssertEqual(search.localized(on: youtube), .search("rockets", site: site("youtube")))
        XCTAssertEqual(search.localized(on: PageContext(url: nil, isBlank: true)), .search("rockets", site: site("google")))
        // Another site has its own search box, and an app has its own search: the screen decides.
        XCTAssertNil(search.localized(on: PageContext(url: URL(string: "https://example.com"), isBlank: false)))
        XCTAssertNil(search.localized(on: nil))
        XCTAssertEqual(NaturalIntent.media(.mute).localized(on: nil), .media(.mute))
    }

    func testLookalikeHostIsNotTheRealSite() {
        XCTAssertNil(SearchSite.at(URL(string: "https://youtube.com.example.org/")!))
        XCTAssertEqual(SearchSite.at(URL(string: "https://m.youtube.com/")!)?.id, "youtube")
    }

    // MARK: Play and pick

    func testPlaySomethingByName() {
        XCTAssertEqual(NaturalIntent("play music from Interstellar"), .playYouTube(query: "Interstellar"))
        XCTAssertEqual(NaturalIntent("play the music from the Interstellar"), .playYouTube(query: "Interstellar music"))
        XCTAssertEqual(
            NaturalIntent("play the Champions League final highlights"),
            .pickItem(PickRequest(.video, .title("Champions League final highlights"), orSearch: true)))
        XCTAssertEqual(
            NaturalIntent("play Simon and Garfunkel"),
            .pickItem(PickRequest(.video, .title("Simon and Garfunkel"), orSearch: true)))
    }

    func testPlayThingsThatNeedTheScreen() {
        for phrase in [
            "play it", "play this", "play the recording in the message", "play the voice message", "play the video",
            "play the video with the green car", "play lo-fi beats on Spotify", "play chess", "play that again",
        ] {
            XCTAssertNil(NaturalIntent(phrase), phrase)
        }
    }

    func testPickByPosition() {
        XCTAssertEqual(NaturalIntent("play the first video"), .pickItem(PickRequest(.video, .position(1))))
        XCTAssertEqual(NaturalIntent("open the third video"), .pickItem(PickRequest(.video, .position(3))))
        XCTAssertEqual(NaturalIntent("open the second result"), .pickItem(PickRequest(.result, .position(2))))
        XCTAssertEqual(NaturalIntent("play the second one"), .pickItem(PickRequest(.any, .position(2))))
        XCTAssertEqual(NaturalIntent("play video number 4"), .pickItem(PickRequest(.video, .position(4))))
        XCTAssertNil(NaturalIntent("open the first email"))
        XCTAssertNil(NaturalIntent("open the first link in this article"))
    }

    func testPickByTitle() {
        XCTAssertEqual(
            NaturalIntent("play the video with Dr. Comet"),
            .pickItem(PickRequest(.video, .title("Dr. Comet"), orSearch: true)))
        XCTAssertEqual(
            NaturalIntent("play the Polestar 4 video"),
            .pickItem(PickRequest(.video, .title("Polestar 4"), orSearch: true)))
        // "open" may mean a file in Finder, so it never turns into a YouTube search.
        XCTAssertEqual(
            NaturalIntent("open the Polestar 4 video"), .pickItem(PickRequest(.video, .title("Polestar 4"))))
        XCTAssertEqual(
            NaturalIntent("open the link about pricing"), .pickItem(PickRequest(.link, .title("pricing"))))
    }

    // MARK: Closing

    func testClosingAppsAndTabs() {
        XCTAssertEqual(NaturalIntent("close Telegram"), .closeApp("Telegram", quit: false))
        XCTAssertEqual(NaturalIntent("quit Notes"), .closeApp("Notes", quit: true))
        XCTAssertEqual(NaturalIntent("close the green car tab"), .closeTabNamed("green car"))
        XCTAssertEqual(NaturalIntent("close YouTube"), .closeTabNamed("YouTube"))
        for phrase in ["close it", "close the door", "quit the game", "close all tabs", "close the browser"] {
            XCTAssertNil(NaturalIntent(phrase), phrase)
        }
    }

    func testAgain() {
        for phrase in ["a little more", "again", "more", "do it again", "one more time"] {
            XCTAssertEqual(NaturalIntent(phrase), .again, phrase)
        }
    }

    func testOnlyStepsAreRepeatable() {
        XCTAssertTrue(NaturalIntent.scroll(dy: 3).isRepeatable)
        XCTAssertTrue(NaturalIntent.media(.volumeUp).isRepeatable)
        for intent in [NaturalIntent.media(.mute), .browserNav(.closeTab), .openApp("Notes"), .again] {
            XCTAssertFalse(intent.isRepeatable, "\(intent)")
        }
    }

    func testNamingTheBrowserOpensItFirst() {
        XCTAssertEqual(StreamingClauseSplitter.splitChainedFinal("open YouTube in Safari"), ["open Safari", "open YouTube"])
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal("search YouTube for piano in the Chrome browser"),
            ["open Google Chrome", "search YouTube for piano"])
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal("open wikipedia in Firefox and scroll down"),
            ["open Firefox", "open wikipedia", "scroll down"])
        // Only web requests: these mean something inside the browser.
        for text in ["open the settings in Chrome", "write the word safari in Chrome"] {
            XCTAssertEqual(StreamingClauseSplitter.splitChainedFinal(text), [text])
        }
    }

    func testLeavingFullScreenIsNotAnAppName() {
        for text in ["exit full screen", "exit the full screen", "leave full screen", "get out of full screen", "close full screen mode"] {
            XCTAssertEqual(NaturalIntent(text), .exitFullScreen, text)
        }
        XCTAssertEqual(NaturalIntent("make Notes full screen"), .windowLayout(.tile(.maximize, app: "Notes")))
    }

    // MARK: Several commands in one breath

    func testSkydiveStyleSentence() {
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal("Open Safari, open YouTube and play the Champions League final"),
            ["Open Safari", "open YouTube", "play the Champions League final"])
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal("open new tab and search hiking boots"),
            ["open new tab", "search hiking boots"])
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal("search for rockets and play the first video"),
            ["search for rockets", "play the first video"])
    }

    func testFreeTextIsNotCutAtAnActionWord() {
        for phrase in ["search for stop and go traffic", "play Rock and Roll"] {
            XCTAssertEqual(StreamingClauseSplitter.splitChainedFinal(phrase), [phrase])
        }
    }

    func testFreeTextNeverRunsBeforeTheSentenceEnds() {
        var splitter = StreamingClauseSplitter()
        XCTAssertEqual(splitter.consumePartial("search for rockets and play the first video"), [])
        XCTAssertEqual(splitter.consumePartial("close Telegram and open Safari now"), [])
    }
}

final class PageLinksTests: XCTestCase {
    private func link(_ title: String, _ url: String, _ x: CGFloat, _ y: CGFloat, heading: Bool = false) -> PageLink {
        PageLink(title: title, url: URL(string: url)!, rect: CGRect(x: x, y: y, width: 200, height: 20), isHeading: heading)
    }
    private let page = URL(string: "https://www.youtube.com/results?search_query=x")!

    /// The thumbnail and the title are separate links to one video, and channel links sit between them.
    private var results: [PageLink] {
        [
            link("Home", "https://www.youtube.com/", 0, 0),
            link("Sponsored lamp", "https://www.googleadservices.com/pagead/aclk?x=1", 300, 90),
            link("12:01", "https://www.youtube.com/watch?v=AAA&pp=1", 300, 200),
            link("Dr. Comet season recap", "https://www.youtube.com/watch?v=AAA", 700, 210),
            link("Go to channel Film Desk", "https://www.youtube.com/@filmdesk", 700, 240),
            link("4:10", "https://www.youtube.com/watch?v=BBB", 300, 500),
            link("Jon Appleby rebuilds a car", "https://www.youtube.com/watch?v=BBB", 700, 505),
            link("Short clip", "https://www.youtube.com/shorts/CCC", 300, 800),
        ]
    }

    func testEachVideoCountsOnceInReadingOrder() {
        XCTAssertEqual(PageLinks.videos(in: results, page: page).map(\.title), ["Dr. Comet season recap", "Jon Appleby rebuilds a car"])
    }

    func testPositionAndLast() {
        XCTAssertEqual(PageLinks.pick(PickRequest(.video, .position(1)), in: results, page: page)?.title, "Dr. Comet season recap")
        XCTAssertEqual(PageLinks.pick(PickRequest(.any, .position(-1)), in: results, page: page)?.title, "Jon Appleby rebuilds a car")
        XCTAssertNil(PageLinks.pick(PickRequest(.video, .position(9)), in: results, page: page))
    }

    func testCountingStartsAtTheFirstVideoStillOnScreen() {
        let window = CGRect(x: 0, y: 400, width: 1200, height: 700)
        XCTAssertEqual(
            PageLinks.pick(PickRequest(.video, .position(1)), in: results, page: page, visible: window)?.title,
            "Jon Appleby rebuilds a car")
        // A title is found wherever it is on the page.
        XCTAssertEqual(
            PageLinks.pick(PickRequest(.video, .title("Dr. Comet")), in: results, page: page, visible: window)?.title,
            "Dr. Comet season recap")
    }

    func testOnlyARealChangeOfPageCountsAsOpened() {
        let home = URL(string: "https://www.youtube.com/")!, results = URL(string: "https://www.youtube.com/results?search_query=a")!
        XCTAssertFalse(PageLinks.hasArrived(at: results, from: home, now: home))
        XCTAssertFalse(PageLinks.hasArrived(at: results, from: home, now: nil))
        XCTAssertTrue(PageLinks.hasArrived(at: results, from: home, now: results))
        // A sign-in page or another redirect is still a new page.
        XCTAssertTrue(PageLinks.hasArrived(at: results, from: home, now: URL(string: "https://consent.youtube.com/m")!))
        // Asking for the page already open is not a failure.
        XCTAssertTrue(PageLinks.hasArrived(at: home, from: home, now: home))
    }

    func testResultsPageMustBeForTheSameSearch() {
        let ours = URL(string: "https://www.youtube.com/results?search_query=salt+%26+pepper&sp=1")!
        XCTAssertTrue(PageLinks.isYouTubeResults(ours, for: "Salt & Pepper"))
        XCTAssertFalse(PageLinks.isYouTubeResults(ours, for: "sugar"))
        XCTAssertFalse(PageLinks.isYouTubeResults(URL(string: "https://www.youtube.com/")!, for: "sugar"))
    }

    func testTitleToleratesMishearingButNeverGuesses() {
        XCTAssertEqual(
            PageLinks.pick(PickRequest(.video, .title("John Appleby")), in: results, page: page)?.title,
            "Jon Appleby rebuilds a car")
        XCTAssertNil(PageLinks.pick(PickRequest(.video, .title("chess with Ada Lovelace")), in: results, page: page))
        // A channel is not a video.
        XCTAssertNil(PageLinks.pick(PickRequest(.video, .title("Film Desk")), in: results, page: page))
    }

    func testGridIsReadRowByRow() {
        let grid = [
            link("C", "https://www.youtube.com/watch?v=3", 0, 400), link("B", "https://www.youtube.com/watch?v=2", 400, 104),
            link("A", "https://www.youtube.com/watch?v=1", 0, 100),
        ]
        XCTAssertEqual(PageLinks.videos(in: grid, page: page).map(\.title), ["A", "B", "C"])
    }

    func testTheVideoAlreadyPlayingIsSkipped() {
        let watch = URL(string: "https://www.youtube.com/watch?v=AAA")!
        XCTAssertEqual(PageLinks.videos(in: results, page: watch).map(\.title), ["Jon Appleby rebuilds a car"])
    }

    func testSearchResultsSkipTheSearchEngineItself() {
        let google = URL(string: "https://www.google.com/search?q=lamps")!
        let links = [
            link("Images", "https://www.google.com/search?q=lamps&tbm=isch", 0, 50, heading: true),
            link("Lamp ad", "https://www.googleadservices.com/pagead/aclk?a", 0, 90, heading: true),
            link("A footnote", "https://example.org/note", 0, 100),
            link("Best desk lamps", "https://example.com/lamps", 0, 200, heading: true),
            link("Lamp shop", "https://example.net/shop", 0, 300, heading: true),
        ]
        XCTAssertEqual(PageLinks.pick(PickRequest(.result, .position(1)), in: links, page: google)?.title, "Best desk lamps")
        XCTAssertEqual(PageLinks.pick(PickRequest(.any, .position(2)), in: links, page: google)?.title, "Lamp shop")
    }

    func testLinkPositionsOnOrdinaryPagesAreNotGuessed() {
        let blog = URL(string: "https://example.com/post")!
        let links = [link("Pricing", "https://example.com/pricing", 0, 0), link("Contact", "https://example.com/c", 90, 0)]
        XCTAssertNil(PageLinks.pick(PickRequest(.any, .position(1)), in: links, page: blog))
        XCTAssertEqual(PageLinks.pick(PickRequest(.link, .title("pricing")), in: links, page: blog)?.title, "Pricing")
    }

    func testTwoDifferentLinksWithTheSameNameAreNotGuessed() {
        let blog = URL(string: "https://example.com/post")!
        let links = [link("Read more", "https://example.com/1", 0, 0), link("Read more", "https://example.com/2", 0, 90)]
        XCTAssertNil(PageLinks.pick(PickRequest(.link, .title("read more")), in: links, page: blog))
    }
}
