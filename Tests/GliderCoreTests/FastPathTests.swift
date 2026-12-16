import XCTest

@testable import GliderCore

final class FastPathTests: XCTestCase {
    let r = CGRect(x: 15, y: 20, width: 100, height: 30)
    func testFileIdentity() throws {
        let q = try XCTUnwrap(Request("Open invoice 1034."))
        let rows = ["invoice_1043.pdf", "invoice_1034.pdf", "invoice_1430.pdf"].map { Candidate($0, .row, r) }
        XCTAssertEqual(q.matches(rows), [1])
        XCTAssertEqual(q.matches(rows + [rows[1]]), [1, 3])
        XCTAssertNil(q.ocrIndex(rows + [rows[1]]))
        XCTAssertNil(q.ocrIndex([rows[0]]))
    }
    func testFolderAndButton() throws {
        let q = try XCTUnwrap(Request("Where is the junk folder? Just show me."))
        let items = [Candidate("Junk", .button, r), Candidate("Junk", .row, r)]
        XCTAssertEqual(q.verb, .point)
        XCTAssertEqual(q.matches(items), [1])
        XCTAssertNil(q.ocrIndex(items))
    }
    func testSwitchAndField() throws {
        let q = try XCTUnwrap(Request("Turn on auto-brightness"))
        let items = [Candidate("Auto Brightness", .toggle, r, state: true)]
        XCTAssertEqual(q.verb, .toggle(true))
        XCTAssertEqual(q.matches(items), [0])
        XCTAssertNil(q.ocrIndex(items))
        let field = try XCTUnwrap(Request("Put my cursor in the email box."))
        XCTAssertEqual(field.matches([Candidate("Email", .button, r), Candidate("Email", .field, r)]), [1])
        XCTAssertNil(field.ocrIndex([Candidate("Email", .label, r)]))
        XCTAssertNil(Request("Do some work for me"))
    }
    func testConfirmEvenWhenModelOmitsRisk() {
        let policy = SafetyPolicy()
        let call = ParsedCall(
            action: .click(x: 1, y: 1, button: .left, count: 1), modelSaysRisky: false, intent: "Proceed")
        for label in ["Send", "Delete account", "Buy now", "Share", "Don't Save", ""] {
            guard case .ask = policy.check(call, frontmostBundleID: "com.apple.Safari", target: label) else {
                return XCTFail(label)
            }
        }
        guard case .ask = policy.check(call, frontmostBundleID: "com.apple.mail", target: "Go") else {
            return XCTFail()
        }
    }
    func testInvalidatedResponsesCannotRebind() {
        var g = TurnGuard()
        let current = g.invalidate()
        XCTAssertTrue(g.bind("a", to: current))
        XCTAssertFalse(g.bind("b", to: current))
        XCTAssertTrue(g.accepts(current, "a"))
        let next = g.invalidate()
        XCTAssertFalse(g.accepts(current, "a"))
        XCTAssertFalse(g.bind("late", to: current))
        XCTAssertTrue(g.bind("b", to: next))
        XCTAssertFalse(g.accepts(next, "a"))
    }
    func testSessionAcknowledgement() {
        XCTAssertEqual(Realtime.parse(#"{"type":"session.created"}"#), .created)
        XCTAssertEqual(Realtime.parse(#"{"type":"session.updated"}"#), .sessionReady)
    }
    func testCosts() throws {
        let usage: [String: Any] = [
            "input_tokens": 100, "output_tokens": 40, "input_token_details": ["audio_tokens": 100],
            "output_token_details": ["audio_tokens": 40],
        ]
        XCTAssertEqual(
            try XCTUnwrap(Pricing.usd(model: "gpt-realtime-2.1-mini", usage: usage)), 0.0018,
            accuracy: 0.0000001)
        XCTAssertEqual(
            try XCTUnwrap(Pricing.usd(model: "gpt-realtime-2.1", usage: usage)), 0.00576, accuracy: 0.0000001)
        XCTAssertEqual(
            try XCTUnwrap(Pricing.usd(model: "gpt-6-luna", usage: ["input_tokens": 500, "output_tokens": 30])),
            0.000065, accuracy: 1e-9)
        XCTAssertNil(Pricing.usd(model: "gpt-6-luna", usage: [:]))
        XCTAssertNil(Pricing.usd(model: "other", usage: usage))
    }
    func testCachedCosts() throws {
        let usage: [String: Any] = [
            "input_tokens": 300, "output_tokens": 20,
            "input_token_details": [
                "audio_tokens": 100, "image_tokens": 100, "cached_tokens": 150,
                "cached_tokens_details": ["audio_tokens": 50, "image_tokens": 50, "text_tokens": 50],
            ] as [String: Any],
            "output_token_details": ["audio_tokens": 10],
        ]
        XCTAssertEqual(
            try XCTUnwrap(Pricing.usd(model: "gpt-realtime-2.1-mini", usage: usage)), 0.000816, accuracy: 1e-9)
    }
    func testBadNumbers() {
        let m = ScreenMapping(
            displayX: 0, displayY: 0, displayWidth: 10, displayHeight: 10, imageWidth: 10, imageHeight: 10)
        XCTAssertThrowsError(try Tools.parse(name: "click", argumentsJSON: #"{"x":true,"y":1}"#, mapping: m))
        XCTAssertNoThrow(
            try Tools.parse(name: "scroll", argumentsJSON: #"{"x":1,"y":1,"dy":1e100}"#, mapping: m))
    }
}
