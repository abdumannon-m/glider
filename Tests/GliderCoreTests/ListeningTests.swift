import XCTest

@testable import GliderCore

final class ListeningTests: XCTestCase {
    // MARK: Joining a sentence cut in two

    func testCutOffSentenceIsJoinedToTheNextOne() {
        var joiner = UtteranceJoiner()
        XCTAssertEqual(joiner.hear("split screen with", at: 10), .waitForMore("split screen with"))
        XCTAssertEqual(joiner.hear("Notes", at: 12), .run("split screen with Notes"))
        XCTAssertEqual(joiner.hear("Notes", at: 13), .run("Notes"))
    }

    func testNewCommandReplacesAnUnfinishedOne() {
        var joiner = UtteranceJoiner()
        _ = joiner.hear("play music from", at: 10)
        XCTAssertEqual(joiner.hear("open Telegram", at: 12), .run("open Telegram"))
    }

    func testUnfinishedSentenceExpires() {
        var joiner = UtteranceJoiner()
        _ = joiner.hear("play music from", at: 10)
        XCTAssertNil(joiner.expire(at: 12))
        XCTAssertEqual(joiner.expire(at: 10 + UtteranceJoiner.patience), "play music from")
        XCTAssertEqual(joiner.hear("Interstellar", at: 30), .run("Interstellar"))
    }

    func testCompleteCommandsAreNeverHeld() {
        var joiner = UtteranceJoiner()
        for phrase in ["open Safari", "log in", "turn it on", "zoom in", "how are you", "what is this about", "play"] {
            XCTAssertEqual(joiner.hear(phrase, at: 1), .run(phrase), phrase)
        }
    }

    func testCutOffSearchAndTyping() {
        for (first, second) in [
            ("in the search box search", "Jon Appleby"), ("can you type in", "I am testing"),
            ("search for a channel called", "Ceramics"), ("make the", "font bigger"),
        ] {
            var joiner = UtteranceJoiner()
            XCTAssertEqual(joiner.hear(first, at: 1), .waitForMore(first))
            XCTAssertEqual(joiner.hear(second, at: 3), .run(first + " " + second))
        }
    }

    // MARK: Acting at the pause, before the full silence wait

    func testFinishedCommandRunsAtTheFirstPauseAndOnlyOnce() {
        var splitter = StreamingClauseSplitter()
        XCTAssertEqual(splitter.commitAtPause("open Telegram"), "open Telegram")
        XCTAssertNil(splitter.commitAtPause("open Telegram"))
        XCTAssertEqual(splitter.finish("open Telegram"), [])
    }

    func testShortPauseNeedsBothSilenceAndSettledText() {
        XCTAssertTrue(SpeechEndpoint.isShortPause(quiet: 0.24, sinceTextChanged: 0.25))
        XCTAssertFalse(SpeechEndpoint.isShortPause(quiet: 0.10, sinceTextChanged: 0.60))
        XCTAssertFalse(SpeechEndpoint.isShortPause(quiet: 0.40, sinceTextChanged: 0.05))
    }

    func testSpeechAfterThePauseIsStillHeard() {
        var splitter = StreamingClauseSplitter()
        XCTAssertEqual(splitter.commitAtPause("open Safari"), "open Safari")
        XCTAssertEqual(splitter.finish("open Safari and open YouTube"), ["open YouTube"])
    }

    func testWordsAddedAfterThePauseChangeTheCommandOnlyWhenTheyMatter() {
        var splitter = StreamingClauseSplitter()
        XCTAssertEqual(splitter.commitAtPause("open YouTube"), "open YouTube")
        XCTAssertEqual(splitter.finish("open YouTube in a new tab"), [])
        splitter.reset()
        XCTAssertEqual(splitter.commitAtPause("open Telegram"), "open Telegram")
        XCTAssertEqual(splitter.finish("open Telegram in split view with Notes"), ["open Telegram in split view with Notes"])
    }

    func testOpenEndedCommandsWaitForTheFullPause() {
        var splitter = StreamingClauseSplitter()
        for phrase in [
            "split screen", "search for rockets", "play the first video", "close tab", "open Google",
            "switch to the settings tab", "quit Notes", "hello",
        ] {
            XCTAssertNil(splitter.commitAtPause(phrase), phrase)
        }
    }

    // MARK: Stray words

    func testStrayWordsAreIgnored() {
        for word in ["Lantern", "Harbor", "Velvet", "Pepper"] {
            XCTAssertTrue(VoiceNoise.isStray(word, visibleLabels: ["Inbox", "Send"], answering: false), word)
        }
    }

    func testRealOneWordCommandsAreKept() {
        XCTAssertFalse(VoiceNoise.isStray("Inbox", visibleLabels: ["Inbox"], answering: false))
        XCTAssertFalse(VoiceNoise.isStray("Safari", visibleLabels: [], answering: false))
        XCTAssertFalse(VoiceNoise.isStray("Friday", visibleLabels: [], answering: true))
        XCTAssertFalse(VoiceNoise.isStray("yes", visibleLabels: [], answering: false))
        XCTAssertFalse(VoiceNoise.isStray("continue", visibleLabels: [], answering: false))
        XCTAssertFalse(VoiceNoise.isStray("order pizza", visibleLabels: [], answering: false))
    }

    // MARK: Typing

    func testTypeInDoesNotTypeTheWordIn() {
        XCTAssertEqual(DirectTyping("Type in this is a test"), DirectTyping(text: "this is a test", submit: false))
        XCTAssertEqual(DirectTyping("type hello and send"), DirectTyping(text: "hello", submit: true))
        XCTAssertEqual(DirectTyping("type in here good morning"), DirectTyping(text: "good morning", submit: false))
    }

    func testTypingSomewhereElseIsLeftToTheScreen() {
        for phrase in ["type hello into the search box", "type in the subject line", "write in Russian see you soon", "type"] {
            XCTAssertNil(DirectTyping(phrase), phrase)
        }
    }
}
