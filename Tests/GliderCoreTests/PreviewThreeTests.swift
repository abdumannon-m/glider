import XCTest
@testable import GliderCore

final class PreviewThreeTests: XCTestCase {
    typealias Sample = ScreenMotion.Sample
    private func screen(_ level: UInt8 = 0, patch: UInt8? = nil, size: Int = 5184) -> Sample {
        Sample(pixels: Array(repeating: level, count: size), target: patch.map { Array(repeating: $0, count: 96) })
    }

    func testChangingFramesAndTransientFlashNeverSettle() {
        var motion = ScreenMotion(screen())
        for i in 1...10 {
            XCTAssertEqual(motion.observe(screen(UInt8(i * 20))), .moving)
        }
        for _ in 0..<4 { XCTAssertEqual(motion.observe(screen()), .waiting) }
    }

    func testStableFramesAfterLoadingAndAnimation() {
        var motion = ScreenMotion(screen())
        for _ in 0..<4 { XCTAssertEqual(motion.observe(screen(60), loading: true), .loading) }
        XCTAssertEqual(motion.observe(screen(60)), .moving)
        XCTAssertEqual(motion.observe(screen(120)), .moving)
        XCTAssertEqual(motion.observe(screen(120)), .moving)
        XCTAssertEqual(motion.observe(screen(120)), .settled)
    }

    func testUnrelatedPixelsCannotConfirmClick() {
        var motion = ScreenMotion(screen(patch: 0))
        for _ in 0..<4 { XCTAssertEqual(motion.observe(screen(80, patch: 0)), .waiting) }
        XCTAssertEqual(motion.observe(screen(80, patch: 70)), .moving)
        XCTAssertEqual(motion.observe(screen(80, patch: 70)), .moving)
        XCTAssertEqual(motion.observe(screen(80, patch: 70)), .settled)
    }

    func testSmallNoiseAndInvalidFramesCannotTriggerMotion() {
        var motion = ScreenMotion(screen())
        var pixels = [UInt8](repeating: 0, count: 5184)
        pixels[2] = 140
        XCTAssertEqual(motion.observe(Sample(pixels: pixels)), .waiting)
        XCTAssertEqual(motion.observe(screen(100, size: 0)), .waiting)
        XCTAssertEqual(motion.observe(screen(100, patch: 30)), .waiting)
    }

    func testAlternatingLowContrastEdgesAreDetected() {
        var motion = ScreenMotion(screen(100))
        let stripes = Sample(pixels: (0..<5184).map { $0.isMultiple(of: 2) ? 110 : 90 })
        XCTAssertEqual(motion.observe(stripes), .moving)
    }

    func testSessionBoundedCompactAndRestorable() throws {
        let key = AISession.scope(["provider", "model", "account", "app"])
        var session = AISession()
        for i in 0..<10 {
            XCTAssertTrue(session.remember("Question \(i)", result: String(repeating: "a", count: 500), for: key))
        }
        let data = try JSONEncoder().encode(session)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("account"))
        var restored = try JSONDecoder().decode(AISession.self, from: data)
        let lines = restored.context(for: key)
        XCTAssertEqual(restored.count, 8)
        XCTAssertTrue(lines[1].contains("Question 2"))
        XCTAssertLessThan(lines[1].count, lines.last!.count)
        XCTAssertLessThan(lines.joined().count, 1700)
    }

    func testScopeChangesCannotReuseSession() {
        let parts = ["app", "provider", "url", "model", "detail", "credential"]
        let key = AISession.scope(parts)
        for i in parts.indices {
            var session = AISession()
            session.remember("Find reports", result: "Three reports", for: key)
            var other = parts
            other[i] += "2"
            XCTAssertEqual(session.context(for: AISession.scope(other)), [])
            XCTAssertEqual(session.context(for: key), [])
        }
        XCTAssertNotEqual(AISession.scope(["a", "bc"]), AISession.scope(["ab", "c"]))
    }

    func testSessionExpiryAndClockRollback() {
        let start = Date(timeIntervalSince1970: 10000)
        for interval in [-1.0, 1800, 1801] {
            var session = AISession()
            session.remember("How many?", result: "Two", for: "k", now: start)
            XCTAssertTrue(session.context(for: "k", now: start.addingTimeInterval(interval)).isEmpty)
        }
    }

    func testSensitiveTurnsAreExcluded() {
        var session = AISession()
        for sensitive in ["Type hello", "Fill my field", "Password is example", "sk-12345678abcdef",
                          "https://example.org/", "My OTP", "user@example.com"] {
            XCTAssertFalse(session.remember(sensitive, result: "Done", for: "k"))
            XCTAssertFalse(session.remember("Help", result: sensitive, for: "k"))
        }
        XCTAssertEqual(session.count, 0)
    }
}
