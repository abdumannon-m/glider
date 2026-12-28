import AppKit
import GliderCore

// Test-only script. The simulated opponent changes two squares after each confirmed input.
var recordedEvents = [CGEvent]()

@MainActor final class Board: VisualDriver {
    var pieces = Array("♜♞♝♛♚♝♞♜♟♟♟♟♟♟♟♟" + String(repeating: " ", count: 32) + "♙♙♙♙♙♙♙♙♖♘♗♕♔♗♘♖")
    let white = [(52, 36), (62, 45), (61, 25), (25, 32), (51, 43), (50, 42)]
    let black = [(12, 28), (1, 18), (8, 16), (6, 21), (11, 19), (5, 12)]
    let config = RouterConfig(
        apiKey: "placeholder", model: "test", detailModel: "test",
        baseURL: "http://127.0.0.1:" + CommandLine.arguments[1])
    let mapping = ScreenMapping(
        displayX: -640, displayY: 0, displayWidth: 640, displayHeight: 640, imageWidth: 640, imageHeight: 640)
    var sent = 0, replies = 0, confirmedCount = 0, locks = 0
    var delay: Int?
    var suspendAtThree = true
    var cancelled = false
    var simulateStale = false
    var blockOnReview = false
    var testFailure = false
    var trial = 0

    func validate() throws { if cancelled { throw CancellationError() } }
    func lock(_ surface: VisualSurface, frame: Frame) async throws { locks += 1 }
    func confirmed() { confirmedCount += 1 }
    func publish(_ state: VisualCheckpoint, label: String) {
        if label == "Waiting for a change" {
            delay = 3
            if suspendAtThree && confirmedCount == 3 { cancelled = true }
        }
    }

    func capture(fresh: Bool) async throws -> Frame {
        if let n = delay {
            if n == 0 {
                move(black[replies])
                replies += 1
                delay = nil
            } else {
                delay = n - 1
            }
        }
        let ctx = CGContext(
            data: nil, width: 640, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: 0.3, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 640))
        for index in pieces.indices {
            let col = index % 8
            let row = index / 8
            let x = CGFloat(col + 1) * 64
            let y = CGFloat(8 - row) * 64
            ctx.setFillColor(gray: (col + row).isMultiple(of: 2) ? 0.86 : 0.48, alpha: 1)
            ctx.fill(CGRect(x: x, y: y, width: 64, height: 64))
            if pieces[index] != " " {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 49), .foregroundColor: NSColor.black,
                ]
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(string: String(pieces[index]), attributes: attrs))
                ctx.textPosition = CGPoint(x: x + 7, y: y + 12)
                CTLineDraw(line, ctx)
            }
        }
        return Frame(mapping: mapping, image: ctx.makeImage()!, display: 1)
    }

    func decide(_ state: VisualCheckpoint, frame: Frame) async throws -> ModelReply {
        if !testFailure { return try await Router.inspectSurface(config, state, frame) }
        trial += 1
        if simulateStale && trial == 1 { move((52, 36)) }
        let text =
            trial == 1
            ? #"{"action":"drag","from":[5,7],"to":[5,5],"summary":"Move","effect":"none","risky":false}"#
            : #"{"action":"stop","summary":"Board changed","effect":"none"}"#
        return ModelReply(output: [["content": [["text": text]]]], dollars: 0)
    }

    func authorize(_ gesture: SurfaceGesture, summary: String) async throws {
        if blockOnReview { move((52, 36)) }
    }

    func move(_ pair: (Int, Int)) {
        precondition(pieces[pair.0] != " ")
        pieces[pair.1] = pieces[pair.0]
        pieces[pair.0] = " "
    }

    func execute(_ gesture: SurfaceGesture) async throws {
        func center(_ index: Int) -> CGPoint { CGPoint(x: -640 + 96 + 64 * (index % 8), y: 96 + 64 * (index / 8)) }
        precondition(!testFailure && sent == replies)
        let expected = white[sent]
        precondition(gesture.start == center(expected.0) && gesture.end == center(expected.1))
        let count = recordedEvents.count
        try await InputExecutor().drag(from: gesture.start, to: gesture.end!, valid: { true })
        let events = recordedEvents.dropFirst(count)
        precondition(events.last?.type == .leftMouseUp && events.last?.location == gesture.end)
        precondition(events.contains { $0.type == .leftMouseDragged })
        move(expected)
        sent += 1
    }
}

@MainActor func runTests() async throws {
    let board = Board()
    let initial = VisualCheckpoint(goal: VisualGoal("play chess here")!, scope: "test", mapping: board.mapping)
    let first = VisualRun(state: initial, driver: board)
    do {
        _ = try await first.run()
        fatalError("Expected interruption")
    } catch is CancellationError {}
    precondition(board.sent == 3 && board.replies == 2 && first.state.previous != nil)
    board.suspendAtThree = false
    board.cancelled = false
    board.delay = 0
    let resumed = VisualRun(state: first.state, driver: board)
    let result = try await resumed.run()
    precondition(result == "Practice sequence complete" && board.sent == 6 && board.replies == 6)
    precondition(board.confirmedCount == 6 && board.locks == 2 && resumed.state.progress.requests == 14)
    print("PASS six moves and delayed replies, pause, resume and surface reapproval")
    for stale in [true, false] {
        let changed = Board()
        changed.testFailure = true
        changed.simulateStale = stale
        changed.blockOnReview = !stale
        var locked = initial
        locked.surface = first.state.surface
        do {
            _ = try await VisualRun(state: locked, driver: changed).run()
            fatalError("Stale input")
        } catch { precondition(changed.sent == 0 && changed.trial == (stale ? 2 : 1)) }
    }
    print("PASS stale position during inference or approval prevents dispatch")
    recordedEvents.removeAll()
    var checks = 0
    do {
        try await InputExecutor().drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 190, y: 210)) {
            checks += 1
            return checks < 6
        }
        fatalError("Expected drag cancellation")
    } catch is CancellationError {}
    precondition(recordedEvents.filter { $0.type == .leftMouseDown }.count == 1)
    precondition(recordedEvents.filter { $0.type == .leftMouseUp }.count == 1)
    precondition(
        recordedEvents.last?.type == .leftMouseUp && recordedEvents.last?.location != CGPoint(x: 190, y: 210))
    print("PASS interrupted drag releases once at last position")
}
try await runTests()
