import XCTest

@testable import GliderCore

final class PlannerTests: XCTestCase {
    func testState() {
        for text in [
            "Activate the sound switch", "Please switch sound on", "Make sure sound is enabled",
            "Turn sound on", "Switch on sound",
        ] {
            let req = Request(Planner.canonical(text))
            XCTAssertEqual(req?.query, "sound")
            XCTAssertEqual(req?.verb, .toggle(true))
        }
        XCTAssertEqual(Request(Planner.canonical("Switch Bluetooth off"))?.verb, .toggle(false))
        XCTAssertEqual(Request(Planner.canonical("Focus on the filter field"))?.query, "filter")
    }
    func testPreservePayload() {
        for text in ["Fill Project field with Hi! V1.2", "Enter Hi! V1.2 in Project field"] {
            XCTAssertEqual(Planner.field(text), .replace(label: "Project", value: "Hi! V1.2"))
        }
        XCTAssertEqual(Planner.field("Fill Password with unsafe"), .invalid)
        XCTAssertEqual(Planner.field("Enter xx in API key field"), .invalid)
    }
    func testPlan() {
        XCTAssertEqual(
            Planner.chain("Enable sound and then focus subject field then fill Notes with Q3.1")?.map(\.kind),
            ["enable", "focus", "edit"])
        XCTAssertNil(Planner.chain("Turn on sound"))
        for command in [
            "Enable sound then disable sound", "Enable sound then click Send",
            "Fill Project with news then enable Sound", "Enable sound then set Password field to x",
            "Enable aa then enable bb then enable cc then enable dd then enable ee then enable ff",
        ] {
            XCTAssertEqual(Planner.chain(command), [])
        }
    }
    func testRankLateAndPreserveDigits() {
        var items = (0...90).map { Candidate("Folder \($0)", .row, .zero) }
        items.append(Candidate("Travel folder 123", .row, .zero))
        items.append(Candidate("Travel folder 123", .field, .zero))
        let req = Request("Select Travel 123 folder")!
        XCTAssertEqual(Planner.ranked(req, in: items), [91])
        items.append(Candidate("Travel Documents", .row, .zero))
        XCTAssertEqual(Planner.ranked(Request("Select Travel folder")!, in: items).first, 93)
    }
    func testReplies() {
        let items = [
            Candidate("Audio", .toggle, .zero), Candidate("Inbox", .field, .zero),
            Candidate("INBOX!", .field, .zero), Candidate("Edit", .field, .zero),
        ]
        XCTAssertEqual(Planner.choices("[0,3]", lists: [[0], [1, 3]], items: items), [0, 3])
        for response in [
            "[0,1]", "[0,0]", "[0]", "[3,0]", "[0,-1]", "[0,4]", "[0,3,2]", "I choose 0,3", "[]", "[true,3]",
        ] {
            XCTAssertNil(Planner.choices(response, lists: [[0], [1, 3]], items: items))
        }
    }
    func testForm() {
        XCTAssertEqual(
            Planner.chain("Fill fields Name = Sam | Title = VP of Sales"),
            [.edit("Name", "Sam"), .edit("Title", "VP of Sales")])
        XCTAssertEqual(Planner.chain("Fill fields Name = Sam | Name = VP"), [])
        XCTAssertEqual(Planner.chain("Fill fields Title = Sam | PIN = 123"), [])
    }
    func testLinks() {
        XCTAssertEqual(Shortcut("Open website example.org")?.url?.absoluteString, "https://example.org")
        XCTAssertEqual(
            Shortcut("Search Gmail for a/b & b")?.url?.absoluteString,
            "https://mail.google.com/mail/#search/a%2Fb%20%26%20b")
        XCTAssertEqual(
            Shortcut("Draft email to a@b.org Hello&cc=X")?.url?.absoluteString,
            "mailto:a@b.org?body=Hello%26cc%3DX")
        XCTAssertEqual(
            Shortcut("Draft calendar event Meet & plan")?.url?.query, "action=TEMPLATE&text=Meet%20%26%20plan")
        XCTAssertEqual(Shortcut("go to cell b47"), .cell("B47"))
        XCTAssertEqual(Shortcut("Search files for O'Neil"), .files("O'Neil"))
    }
    func testRejectBadShortcuts() {
        for cmd in [
            "Open website file:///etc/hosts", "Open website user@other.com", "Open website http://test.com",
            "Go to cell =1+1", "Go to cell A0", "Launch ../Test", "Draft email to a@b.org?cc=x hello",
            "Search Gmail for a\nb",
        ] {
            XCTAssertEqual(Shortcut(cmd), .invalid, cmd)
        }
        XCTAssertNil(Shortcut("Open invoice"))
    }
}
