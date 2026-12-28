import XCTest

@testable import GliderCore

/// Each test is a mistake Glider made in real use, with the wording changed.
/// When you hit a new one, add it here first, watch it fail, then fix it.
final class RecordedMistakesTests: XCTestCase {

    // MARK: Commands swallowed as dictated text

    func testAppSwitchIsNotDictatedIntoTheFocusedField() {
        XCTAssertNil(DictationComposer.parseFocused("Switch to Safari", activeLanguage: nil))
        XCTAssertNil(DictationComposer.parseFocused("Switch to Safari", activeLanguage: "Russian"))
        XCTAssertNil(DictationComposer.parseFocused("switch to the settings tab", activeLanguage: nil))
    }

    func testCommandAfterPraiseIsNotTranslatedAndTyped() {
        XCTAssertNil(
            DictationComposer.parseFocused(
                "Very good can you go to Safari and play the music from Interstellar", activeLanguage: "Russian"))
    }

    func testDictatedSentenceThatMentionsAnAppIsStillTyped() {
        for sentence in ["I told him to open YouTube", "we go to Reddit for ideas"] {
            XCTAssertNotNil(DictationComposer.parseFocused(sentence, activeLanguage: "Russian"), sentence)
        }
    }

    func testDictationStillWorksInTranslationMode() {
        XCTAssertEqual(
            DictationComposer.parseFocused("the meeting moved to Friday", activeLanguage: "Russian"),
            .compose(instruction: "the meeting moved to Friday", preferredLanguage: "Russian"))
        XCTAssertEqual(
            DictationComposer.parseFocused("switch to Russian", activeLanguage: nil), .setLanguage("Russian"))
        XCTAssertEqual(
            DictationComposer.parseFocused("I am running late, now continue in Russian see you soon", activeLanguage: nil),
            .compose(
                instruction: "I am running late, now continue in Russian see you soon", preferredLanguage: nil))
    }

    // MARK: Everyday phrasings that used to wait for the AI model

    func testFullScreenPhrasings() {
        for phrase in [
            "make a full screen", "you put it in full screen", "I'll go to full screen", "go full screen",
            "make it a full screen", "put it in full screen", "can you make this full screen",
        ] {
            XCTAssertEqual(NaturalIntent(phrase), .windowLayout(.tile(.maximize, app: nil)), phrase)
        }
    }

    func testBareAppAndSiteNames() {
        XCTAssertEqual(NaturalIntent("Safari"), .openApp("Safari"))
        XCTAssertEqual(NaturalIntent("Telegram."), .openApp("Telegram"))
        XCTAssertEqual(NaturalIntent("YouTube"), NaturalIntent("open YouTube"))
        XCTAssertEqual(NaturalIntent("x.com"), NaturalIntent("open x.com"))
        // Everyday words that are also app names must not launch anything on their own.
        for word in ["word", "pages", "numbers", "linear", "edge", "x", "drive", "cursor", "harbor"] {
            XCTAssertNil(NaturalIntent(word), word)
        }
    }

    func testGoToAnApp() {
        XCTAssertEqual(NaturalIntent("go to Safari"), .openApp("Safari"))
        XCTAssertEqual(NaturalIntent("go to YouTube"), NaturalIntent("open YouTube"))
    }

    func testSiteInANewTab() {
        for phrase in ["in a new tab open YouTube", "open YouTube in a new tab"] {
            XCTAssertEqual(NaturalIntent(phrase), NaturalIntent("open YouTube"), phrase)
        }
        XCTAssertEqual(NaturalIntent("open new GitHub app"), NaturalIntent("open GitHub"))
    }

    func testGentleScrolling() {
        XCTAssertEqual(NaturalIntent("scroll up a little bit"), .scroll(dy: -3))
        XCTAssertEqual(NaturalIntent("scroll down a little"), .scroll(dy: 3))
    }

    // MARK: Compound commands

    func testPraiseThenTwoCommands() {
        XCTAssertEqual(
            StreamingClauseSplitter.splitChainedFinal(
                "Very good can you go to Safari and play the music from Interstellar"),
            ["go to Safari", "play the music from Interstellar"])
    }

    // MARK: Sentences cut off by a pause

    func testDanglingEndingsWaitLonger() {
        for phrase in [
            "search for a channel called", "play music from", "split screen with", "make the",
            "in the search box search", "write a message saying",
        ] {
            XCTAssertTrue(SpeechEndpoint.isIncomplete(phrase), phrase)
        }
    }

    func testFinishedSentencesDoNotWaitLonger() {
        for phrase in ["how are you", "close this", "read this", "translate that", "thank you", "open Safari please"] {
            XCTAssertFalse(SpeechEndpoint.isIncomplete(phrase), phrase)
        }
    }
}
