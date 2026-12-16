import XCTest

@testable import GliderCore

final class WindowTests: XCTestCase {
    func testWindowCommands() {
        XCTAssertEqual(WindowCommand("List controls."), .list)
        XCTAssertEqual(WindowCommand("What changed?"), .changes)
        XCTAssertEqual(WindowCommand("Click control 42."), .activate(42))
        XCTAssertEqual(WindowCommand("Point at control 1"), .point(1))
        XCTAssertEqual(WindowCommand("Click control -1"), .invalid)
        XCTAssertEqual(WindowCommand("Click control 13 and send"), .invalid)
        XCTAssertNil(WindowCommand("Open invoice 1034"))
    }
    func testReplacement() {
        XCTAssertEqual(
            WindowCommand("Set Project field to Atlas v1.2!"), .replace(label: "Project", value: "Atlas v1.2!"))
        XCTAssertEqual(WindowCommand("Set Password field to X"), .invalid)
        XCTAssertEqual(WindowCommand("Set Project field to a\nb"), .invalid)
        XCTAssertEqual(WindowCommand("Set Project field to "), .invalid)
    }
    func testChangeIdentity() {
        let a = Candidate("A", .toggle, .zero, state: false)
        let b = Candidate("B", .row, .zero)
        let c = Candidate("C", .button, .zero)
        let d = Candidate("A", .toggle, .zero, state: true)
        let changes = ControlDelta(old: [a, b], new: [c, d])
        XCTAssertEqual(changes.changed, [d])
        XCTAssertEqual(changes.added, [c])
        XCTAssertEqual(changes.removed, [b])
        XCTAssertTrue(ControlDelta(old: [a, b], new: [b, a]).changed.isEmpty)
        XCTAssertTrue(ControlDelta(old: [a, d], new: [d, a]).changed.isEmpty)
    }
    func testFirstMilestones() {
        var t = StepTimes(now: 8)
        t.mark(.frame, now: 8.031)
        t.mark(.frame, now: 8.055)
        t.mark(.dispatch, now: 8.18)
        t.reviewed(since: 8.05, now: 8.15)
        XCTAssertEqual(t.summary, "frame 31 · dispatch 180 · review 100 ms")
        XCTAssertNil(t.offsets[.verified])
    }
}
