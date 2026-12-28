import XCTest
@testable import GliderCore

final class MilestoneTests: XCTestCase {
    func testEarlyCorrectionCancelsFirstAndDoesNotRepeatOnFinal() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("Open Safari actually", active: "open Safari", event: .partial), .cancel)
        XCTAssertEqual(c.update("Open Safari actually open", active: nil, event: .partial), .hold)
        let revision = "Open Safari actually open Telegram"
        XCTAssertEqual(c.update(revision, active: nil, event: .pause), .replace("open Telegram"))
        XCTAssertEqual(c.update(revision, active: "open Telegram", event: .partial), .hold)
        XCTAssertEqual(c.update(revision + ".", active: nil, event: .final), .hold)
    }

    func testMultipleCorrectionsEvenWithNoRecognizerFinal() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("Actually open Telegram", active: "open Safari", event: .pause), .replace("open Telegram"))
        XCTAssertEqual(c.update("Actually open Telegram, no open Notes", active: "open Telegram", event: .partial), .cancel)
        XCTAssertEqual(c.update("Actually open Telegram, no open Notes", active: nil, event: .final), .replace("open Notes"))
    }

    func testWithdrawnCorrectionDoesNotReviveCancelledWork() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("actually", active: "open Notes", event: .partial), .cancel)
        XCTAssertEqual(c.update("open Notes", active: nil, event: .final), .hold)
    }

    func testTrailingInsteadAndLiteralDictation() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("actually open Telegram instead", active: "open Notes", event: .final), .replace("open Telegram"))
        var words = StreamingCorrection()
        XCTAssertEqual(words.update("actually type I actually love Swift", active: "open Safari", event: .final),
                       .replace("type I actually love Swift"))
    }

    func testContinuationSkipsAlreadyCommittedReplacement() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("actually open Telegram", active: "open Notes", event: .pause), .replace("open Telegram"))
        XCTAssertEqual(c.update("actually open Telegram then", active: nil, event: .partial), .hold)
        XCTAssertEqual(c.update("actually open Telegram then open Safari", active: nil, event: .final), .append(["open Safari"]))
    }

    func testDestructiveReplacementWaitsForFinal() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("actually close tab", active: "open Notes", event: .pause), .cancel)
        XCTAssertEqual(c.update("actually close tab", active: nil, event: .final), .replace("close tab"))
    }

    func testNoCommandsFromDictationOrSearchTerms() {
        for text in ["type actually open Notes", "write I actually need this", "search for actually useful books",
                     "search for instead of", "type interrupt with open Safari"] {
            var c = StreamingCorrection()
            XCTAssertEqual(c.update(text, active: "open Notes", event: .partial), .pass, text)
            XCTAssertNil(TaskSteering(text, active: "open Notes"))
        }
    }

    func testCorrectionPreservesOrdinalContextAcrossPartials() {
        var c = StreamingCorrection()
        XCTAssertEqual(c.update("actually make it", active: "play the third video", event: .partial), .cancel)
        XCTAssertEqual(c.update("actually make it the second one", active: nil, event: .final), .replace("open the second video"))
    }

    func testInterruptSyntax() {
        XCTAssertEqual(TaskSteering("Interrupt with Open Music", active: "wait for Save to appear"), .interrupt("Open Music"))
        XCTAssertEqual(TaskSteering("Open Calculator first, then come back", active: "open Notes"), .interrupt("Open Calculator"))
        XCTAssertEqual(TaskSteering("Drop previous task", active: nil), .dropPrevious)
        XCTAssertNil(TaskSteering("type Open Calculator then come back", active: "open Notes"))
    }

    func testPerActionTimingDoesNotUseTurnOffsets() {
        var log = ExecutionTimeline()
        let turn = log.start("Command", now: 1)
        let first = log.start("Type text", now: 1.2)
        log.end(first, .finished, now: 1.5)
        let second = log.start("Set switch", now: 1.6)
        XCTAssertEqual(log.entries[2].milliseconds(at: 1.65), 50, accuracy: 0.01)
        log.end(second, .verified, now: 1.7)
        log.end(turn, .finished, now: 2)
        XCTAssertEqual(log.entries[0].milliseconds(at: 9), 1000, accuracy: 0.01)
        XCTAssertEqual(log.entries[1].milliseconds(at: 9), 300, accuracy: 0.01)
        XCTAssertEqual(log.entries[2].milliseconds(at: 9), 100, accuracy: 0.01)
    }

    func testTimingBoundedHistoryAndLateCompletion() {
        var log = ExecutionTimeline()
        let first = log.start("Command", now: 1)
        for _ in 0..<90 {
            let row = log.start("Click")
            log.end(row, .finished)
        }
        XCTAssertEqual(log.entries.count, 60)
        log.clearFinished()
        XCTAssertEqual(log.entries.map(\.id), [first])
        log.closeRunning(.interrupted, now: 2)
        log.end(first, .verified, now: 4)
        XCTAssertEqual(log.entries.first?.outcome, .interrupted)
        XCTAssertEqual(log.entries.first?.ended, 2)
    }
}
