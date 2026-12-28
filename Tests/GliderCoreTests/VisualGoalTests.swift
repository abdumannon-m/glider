import XCTest

@testable import GliderCore

final class VisualGoalTests: XCTestCase {
    private let square = [0, 0, 1000, 0, 1000, 1000, 0, 1000]
    private let window = CGRect(x: -1000, y: 50, width: 800, height: 800)
    private func parse(_ raw: String) throws -> VisualDecision { try VisualDecision.parse(raw) }
    private func gesture(_ a: Int = 2) throws -> SurfaceGesture {
        try SurfaceGesture(
            parse(
                """
                {"action":"drag","from":[\(a),7],"to":[2,5],"summary":"Move","effect":"none","risky":false}
                """), surface: VisualSurface(corners: square, columns: 8, rows: 8), window: window)
    }

    func testRoute() {
        XCTAssertEqual(VisualGoal("Play chess.")?.chess, true)
        XCTAssertEqual(VisualGoal("play chess against the computer")?.onScreen, false)
        XCTAssertEqual(VisualGoal("play chess here")?.onScreen, true)
        XCTAssertEqual(VisualGoal("play this chess game")?.onScreen, true)
        XCTAssertEqual(VisualGoal("Visual task: Sort the tiles")?.instruction, "Sort the tiles")
        XCTAssertNotNil(VisualGoal("Drag the star to the circle"))
        XCTAssertNotNil(VisualGoal(ScreenMap.stripConversational("Can you play chess?")))
        for text in [
            "play chess videos", "play chess on YouTube", "play music", "play chessboard sounds",
            "how do I play chess", "visual task", "drag", "chess", "open Settings",
        ] {
            XCTAssertNil(VisualGoal(text), text)
        }
    }

    func testGridAndNegativeDisplay() throws {
        let move = try gesture()
        XCTAssertEqual(move.start, CGPoint(x: -850, y: 700))
        XCTAssertEqual(move.end, CGPoint(x: -850, y: 500))
        XCTAssertFalse(move.risky)
        XCTAssertThrowsError(try gesture(9))
        XCTAssertThrowsError(try gesture(0))
    }

    func testSquareNamesMatchBothOrientations() throws {
        let grid = try VisualSurface(corners: square, columns: 8, rows: 8)
        let move = try parse(
            #"{"action":"drag","source":"c3","destination":"d5","effect":"none","summary":"Move"}"#)
        let white = try SurfaceGesture(move, surface: grid, window: window, bottom: .white)
        let black = try SurfaceGesture(move, surface: grid, window: window, bottom: .black)
        XCTAssertEqual(white.addresses, [[3, 6], [4, 4]])
        XCTAssertEqual(white.description, "drag c3 → d5")
        XCTAssertEqual(black.addresses, [[6, 3], [5, 5]])
        XCTAssertEqual(black.start, CGPoint(x: -450, y: 300))
        XCTAssertEqual(black.end, CGPoint(x: -550, y: 500))
        XCTAssertEqual(try BoardBottom.white.address("h8"), [8, 1])
        XCTAssertEqual(try BoardBottom.black.address("a1"), [8, 1])
        XCTAssertThrowsError(try SurfaceGesture(move, surface: grid, window: window))
    }

    func testAmbiguousOrInvalidSquareNames() throws {
        let grid = try VisualSurface(corners: square, columns: 8, rows: 8)
        for name in ["", "a", "a0", "c9", "i2", "d13", "a4 ", "♙", "A1"] {
            XCTAssertThrowsError(try BoardBottom.white.address(name))
        }
        for raw in [
            #"{"action":"click","source":"b2","from":[2,7],"summary":"Select","effect":"none"}"#,
            #"{"action":"drag","source":"b2","summary":"Move","effect":"none"}"#,
            #"{"action":"click","source":"b2","destination":"b4","summary":"Move","effect":"none"}"#,
        ] {
            XCTAssertThrowsError(
                try SurfaceGesture(parse(raw), surface: grid, window: window, bottom: .white))
        }
    }

    func testPerspectiveProjection() throws {
        let tilted = try VisualSurface(
            corners: [250, 0, 750, 0, 1000, 1000, 0, 1000], columns: 1, rows: 1)
        let p = try tilted.point([1, 1], in: window)
        XCTAssertEqual(p.x, -600, accuracy: 0.001)
        XCTAssertEqual(p.y, 50 + 800.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(tilted.bounds(in: window), window)
    }

    func testCanvasAndInvalidSurfaces() throws {
        let area = try VisualSurface(corners: square, columns: 0, rows: 0)
        XCTAssertEqual(try area.point([250, 750], in: window), CGPoint(x: -800, y: 650))
        for address in [[], [1], [0, 500], [1, 1000], [500, -1], [1, 2, 3]] {
            XCTAssertThrowsError(try area.point(address, in: window))
        }
        for vertices in [
            [0, 0], [0, 0, 0, 1000, 1000, 1000, 1000, 0], [0, 0, 1000, 0, 0, 1000, 1000, 1000],
            [0, 0, 1000, 0, 1000, 1001, 0, 1000], [0, 0, 0, 0, 0, 0, 0, 0],
        ] {
            XCTAssertThrowsError(try VisualSurface(corners: vertices, columns: 8, rows: 8))
        }
        XCTAssertThrowsError(try VisualSurface(corners: square, columns: 3, rows: 0))
    }

    func testJSONValidation() throws {
        let step = try parse(
            """
            ```json
            {"action":"locate","effect":"none","summary":"Grid","surface":{"columns":4,"rows":2,"corners":[0,0,1000,0,1000,1000,0,1000]}}
            ```
            """)
        XCTAssertEqual(step.surface?.rows, 2)
        XCTAssertThrowsError(
            try parse(
                #"{"action":"locate","effect":"none","summary":"Grid","surface":{"columns":4,"rows":2,"corners":[]}}"#
            ))
        XCTAssertThrowsError(try parse(#"{"action":"type","effect":"none","summary":"Text"}"#))
        XCTAssertThrowsError(try parse(#"{"action":"done","summary":"No evidence"}"#))
        let malformed = try parse(
            #"{"action":"drag","effect":"none","summary":"No destination","from":[1,2]}"#)
        XCTAssertThrowsError(
            try SurfaceGesture(malformed, surface: XCTUnwrap(step.surface), window: window))
    }

    func testChangedCellMap() throws {
        let area = try VisualSurface(corners: square, columns: 8, rows: 8)
        let before = [UInt8](repeating: 0, count: 160 * 160)
        var after = before
        for y in 101...118 {
            for x in 61...78 { after[y * 160 + x] = 245 }
        }
        XCTAssertEqual(
            area.changedCells(previous: before, current: after, width: 160, height: 160), [[4, 6]])
        XCTAssertTrue(area.changedCells(previous: [], current: after, width: 160, height: 160).isEmpty)
    }

    func testTwoSignalsRequired() throws {
        let applied = try parse(#"{"action":"wait","effect":"applied","summary":"Moved"}"#)
        var task = VisualProgress()
        XCTAssertThrowsError(try task.reconcile(applied, changed: true))
        try task.dispatch(gesture())
        XCTAssertThrowsError(try task.dispatch(gesture(4)))
        XCTAssertThrowsError(try task.reconcile(applied, changed: false))
        XCTAssertEqual(task.accepted, 0)
        try task.reconcile(applied, changed: true)
        XCTAssertEqual(task.accepted, 1)
        XCTAssertNil(task.pending)
        XCTAssertThrowsError(try task.dispatch(gesture()))
    }

    func testUncertaintyAndRejectionBudget() throws {
        var task = VisualProgress()
        let unknown = try parse(#"{"action":"wait","effect":"unknown","summary":"Unclear"}"#)
        let rejected = try parse(
            #"{"action":"click","effect":"rejected","summary":"Try selection instead"}"#)
        try task.dispatch(gesture())
        XCTAssertThrowsError(try task.reconcile(unknown, changed: false))
        XCTAssertThrowsError(try task.reconcile(rejected, changed: true))
        try task.reconcile(rejected, changed: false)
        XCTAssertThrowsError(try task.dispatch(gesture()))
        try task.dispatch(gesture(3))
        try task.reconcile(rejected, changed: false)
        try task.dispatch(gesture(4))
        XCTAssertThrowsError(try task.reconcile(rejected, changed: false))
        XCTAssertEqual(task.accepted, 0)
    }

    func testBudgetSurvivesCheckpoint() throws {
        var run = VisualProgress(now: 100)
        for _ in 0..<VisualProgress.requestLimit { try run.beginRequest(now: 105) }
        var restored = run
        XCTAssertThrowsError(try restored.beginRequest(now: 106))
        XCTAssertThrowsError(try restored.check(now: 100 + VisualProgress.duration))
        XCTAssertThrowsError(try run.check(now: 99))
    }
}
