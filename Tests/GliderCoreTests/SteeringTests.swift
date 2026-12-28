import XCTest
@testable import GliderCore

final class SteeringTests: XCTestCase {
    func testExplicitControlWords() {
        XCTAssertEqual(TaskSteering("Stop!", active: nil), .stop)
        XCTAssertEqual(TaskSteering("Scratch that.", active: "open Notes"), .discard)
        XCTAssertEqual(TaskSteering("pause task", active: "open Notes"), .pause)
        XCTAssertEqual(TaskSteering("resume task", active: nil), .resume)
        XCTAssertEqual(TaskSteering("Actually, type Welcome!", active: "open Notes"), .replace("type Welcome!"))
        XCTAssertNil(TaskSteering("pause", active: "play a song"))
        XCTAssertNil(TaskSteering("resume", active: nil))
    }

    func testCorrectionRequiresAnActiveTask() {
        XCTAssertEqual(TaskSteering("Actually, open Safari", active: "open Notes"), .replace("open Safari"))
        XCTAssertEqual(TaskSteering("Instead open Music", active: "open Notes"), .replace("open Music"))
        XCTAssertEqual(TaskSteering("No, stop.", active: "open Notes"), .stop)
        XCTAssertNil(TaskSteering("actually I disagree", active: nil))
        XCTAssertNil(TaskSteering("type actually open Safari", active: "open Notes"))
        XCTAssertNil(TaskSteering("search for how to pause task", active: "open Notes"))
        XCTAssertNil(TaskSteering("open Calculator", active: "open Notes"))
    }

    func testOrdinalAndSearchCorrectionsPreserveIntent() {
        XCTAssertEqual(TaskSteering("actually the second one", active: "play the third video"), .replace("open the second video"))
        XCTAssertEqual(TaskSteering("actually make it the first one", active: "open the third result"), .replace("open the first result"))
        XCTAssertEqual(TaskSteering("actually make it Rust", active: "search YouTube for Swift"), .replace("search YouTube for Rust"))
    }

    func testWaitNeedsStableEvidence() throws {
        var wait = try XCTUnwrap(ControlWait("Wait for Save to appear."))
        XCTAssertFalse(wait.observe(labels: ["Save as"], complete: true))
        XCTAssertFalse(wait.observe(labels: ["Save"], complete: true))
        XCTAssertFalse(wait.observe(labels: [], complete: true))
        XCTAssertFalse(wait.observe(labels: ["SAVE"], complete: true))
        XCTAssertTrue(wait.observe(labels: ["Save"], complete: true))
        XCTAssertNil(ControlWait("type wait for Save to appear"))
        XCTAssertNil(ControlWait("wait for to appear"))
    }

    func testMissingControlAndPartialScansCannotProveDisappearance() throws {
        var wait = try XCTUnwrap(ControlWait("wait for Uploading to disappear"))
        for _ in 0..<3 { XCTAssertFalse(wait.observe(labels: [], complete: true)) }
        XCTAssertFalse(wait.observe(labels: ["Uploading"], complete: true))
        for _ in 0..<3 { XCTAssertFalse(wait.observe(labels: [], complete: false)) }
        XCTAssertFalse(wait.observe(labels: [], complete: true))
        XCTAssertTrue(wait.observe(labels: [], complete: true))
    }

    func testWaitChainDoesNotDispatchOnPartial() {
        let text = "wait for Save to appear then open Notes"
        var stream = StreamingClauseSplitter()
        XCTAssertEqual(stream.consumePartial(text), [])
        XCTAssertEqual(stream.finish(text), ["wait for Save to appear", "open Notes"])
    }

    func testBrowserDestinationNeedsTheRequestedPage() {
        let target = URL(string: "https://www.youtube.com/watch?v=abc")!
        for address in ["https://www.youtube.com/watch?v=xyz", "https://www.youtube.com/watch?v=abc&v=xyz",
                        "https://consent.youtube.com/m", "https://www.youtube.com.evil.test/watch?v=abc",
                        "http://www.youtube.com/watch?v=abc", "https://www.youtube.com/redirect?v=abc"] {
            XCTAssertFalse(PageLinks.matchesDestination(target, observed: URL(string: address)), address)
        }
        XCTAssertFalse(PageLinks.matchesDestination(target, observed: nil))
        XCTAssertTrue(PageLinks.matchesDestination(target, observed: URL(string: "https://www.youtube.com/watch?list=123&v=abc")))
    }

    func testBrowserQueryEncoding() {
        let url = URL(string: "https://example.org/search?q=C%2B%2B%20tutorial")!
        XCTAssertTrue(PageLinks.matchesDestination(url, observed: URL(string: "https://example.org/search/?q=C%2B%2B+tutorial")))
        XCTAssertFalse(PageLinks.matchesDestination(url, observed: URL(string: "https://example.org/search?q=C+++tutorial")))
    }
}
