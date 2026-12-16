import XCTest
@testable import GliderCore

final class GeometryTests: XCTestCase {
    func testImageSizeKeepsShapeAndCapsLongSide() {
        let (w, h) = ScreenMapping.imageSize(displayWidth: 1512, displayHeight: 982, maxSide: 1280)
        XCTAssertEqual(w, 1280)
        XCTAssertEqual(h, 831)
        let (sw, sh) = ScreenMapping.imageSize(displayWidth: 800, displayHeight: 600, maxSide: 1280)
        XCTAssertEqual([sw, sh], [800, 600])
    }

    func testRoundTripOnMainDisplay() {
        let m = ScreenMapping(displayX: 0, displayY: 0, displayWidth: 1512, displayHeight: 982, imageWidth: 1280, imageHeight: 831)
        let s = m.toScreen(imageX: 640, imageY: 415)
        let back = m.toImage(screenX: s.x, screenY: s.y)
        XCTAssertEqual(back.x, 640.5, accuracy: 0.01)
        XCTAssertEqual(back.y, 415.5, accuracy: 0.01)
        XCTAssertEqual(s.x, 756.6, accuracy: 0.1)
    }

    func testSecondDisplayLeftOfMainHasNegativeOrigin() {
        let m = ScreenMapping(displayX: -1920, displayY: -200, displayWidth: 1920, displayHeight: 1080, imageWidth: 1280, imageHeight: 720)
        let s = m.toScreen(imageX: 0, imageY: 0)
        XCTAssertEqual(s.x, -1919.25, accuracy: 0.01)
        XCTAssertEqual(s.y, -199.25, accuracy: 0.01)
        XCTAssertFalse(m.contains(imageX: 1280, imageY: 10))
        XCTAssertFalse(m.contains(imageX: -1, imageY: 10))
    }
}

final class ToolTests: XCTestCase {
    let mapping = ScreenMapping(displayX: 0, displayY: 0, displayWidth: 1440, displayHeight: 900, imageWidth: 1280, imageHeight: 800)

    func testClickParses() throws {
        let call = try Tools.parse(name: "click", argumentsJSON: #"{"x": 100, "y": 200.5, "count": 2}"#, mapping: mapping)
        XCTAssertEqual(call.action, .click(x: 100, y: 200.5, button: .left, count: 2))
        XCTAssertFalse(call.modelSaysRisky)
    }

    func testOffScreenClickIsRejected() {
        XCTAssertThrowsError(try Tools.parse(name: "click", argumentsJSON: #"{"x": 1280, "y": 5}"#, mapping: mapping)) {
            XCTAssertEqual($0 as? ToolError, .outsideScreen)
        }
    }

    func testUnknownToolAndBadJSON() {
        XCTAssertThrowsError(try Tools.parse(name: "run_shell", argumentsJSON: "{}", mapping: mapping)) {
            XCTAssertEqual($0 as? ToolError, .unknownTool("run_shell"))
        }
        XCTAssertThrowsError(try Tools.parse(name: "click", argumentsJSON: "[1,2]", mapping: mapping))
    }

    func testKeysAndRiskFlag() throws {
        let call = try Tools.parse(name: "press_keys",
                                   argumentsJSON: #"{"keys": "cmd+shift+t", "needs_confirmation": true, "intent": "Reopen tab"}"#,
                                   mapping: mapping)
        XCTAssertEqual(call.action, .pressKeys(KeyCombo(keyCode: 17, command: true, shift: true), label: "cmd+shift+t"))
        XCTAssertTrue(call.modelSaysRisky)
        XCTAssertEqual(call.intent, "Reopen tab")
        XCTAssertThrowsError(try KeyCombo.parse("cmd+shift"))
        XCTAssertThrowsError(try KeyCombo.parse("cmd+banana"))
    }

    func testScrollIsClampedAndNeedsDistance() throws {
        let call = try Tools.parse(name: "scroll", argumentsJSON: #"{"x": 5, "y": 5, "dy": 500}"#, mapping: mapping)
        XCTAssertEqual(call.action, .scroll(x: 5, y: 5, dx: 0, dy: 50))
        XCTAssertThrowsError(try Tools.parse(name: "scroll", argumentsJSON: #"{"x": 5, "y": 5}"#, mapping: mapping))
    }

    func testToolDefinitionsAreValidJSON() throws {
        let defs = Tools.definitions(imageWidth: 1280, imageHeight: 800)
        XCTAssertEqual(defs.map { $0["name"] as? String }, ["click", "move_pointer", "scroll", "type_text", "press_keys", "point_at", "wait"])
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: defs))
    }
}

final class SafetyTests: XCTestCase {
    let policy = SafetyPolicy()

    func call(_ action: AgentAction, risky: Bool = false) -> ParsedCall {
        ParsedCall(action: action, modelSaysRisky: risky, intent: risky ? "Send the email" : "")
    }

    func testModelFlagAlwaysAsks() {
        XCTAssertEqual(policy.check(call(.click(x: 1, y: 1, button: .left, count: 1), risky: true), frontmostBundleID: nil),
                       .ask(reason: "Send the email"))
    }

    func testReturnInMessagesAsksButNotInTextEdit() {
        let enter = call(.pressKeys(KeyCombo(keyCode: 36), label: "return"))
        if case .ask = policy.check(enter, frontmostBundleID: "com.apple.MobileSMS") {} else { XCTFail("should ask") }
        XCTAssertEqual(policy.check(enter, frontmostBundleID: "com.apple.TextEdit"), .allow)
    }

    func testCommandDeleteAsksAnywhere() {
        let del = call(.pressKeys(KeyCombo(keyCode: 51, command: true), label: "cmd+delete"))
        if case .ask = policy.check(del, frontmostBundleID: "com.apple.finder") {} else { XCTFail("should ask") }
    }

    func testEscTwiceWithinOneSecond() {
        var d = DoublePressDetector()
        XCTAssertFalse(d.press(at: 10.0))
        XCTAssertTrue(d.press(at: 10.8))
        XCTAssertFalse(d.press(at: 11.0))
        XCTAssertFalse(d.press(at: 12.5))
        XCTAssertTrue(d.press(at: 13.2))
    }

    func testFrameGateSendsOnlyChangedFramesAndNotTooOften() {
        var gate = FrameGate(minInterval: 1.5)
        let a = [UInt8](repeating: 100, count: 160)
        var b = a; for i in 0..<20 { b[i] = 200 }
        XCTAssertTrue(gate.shouldSend(signature: a, at: 0))
        XCTAssertFalse(gate.shouldSend(signature: b, at: 1.0), "too soon")
        XCTAssertFalse(gate.shouldSend(signature: a, at: 2.0), "unchanged")
        XCTAssertTrue(gate.shouldSend(signature: b, at: 2.1))
        XCTAssertTrue(gate.shouldSend(signature: b, at: 2.2, force: true))
    }
}

final class RealtimeTests: XCTestCase {
    func testSessionUpdateShape() throws {
        let msg = Realtime.sessionUpdate(model: "gpt-realtime-2.1", voice: "marin", voiceInput: false, imageWidth: 1280, imageHeight: 800)
        let json = Realtime.encode(msg)
        let back = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let session = try XCTUnwrap(back["session"] as? [String: Any])
        XCTAssertEqual(session["type"] as? String, "realtime")
        let input = try XCTUnwrap((session["audio"] as? [String: Any])?["input"] as? [String: Any])
        XCTAssertTrue(input["turn_detection"] is NSNull, "typing-only sessions turn voice detection off")
        XCTAssertEqual((session["tools"] as? [Any])?.count, 7)
    }

    func testImageMessage() {
        let json = Realtime.encode(Realtime.screenImage(jpeg: Data([1, 2, 3]), note: "Screen now"))
        XCTAssertTrue(json.contains(#""type":"input_image""#))
        XCTAssertTrue(json.contains("data:image/jpeg;base64,AQID"))
    }

    func testParsesServerEvents() {
        XCTAssertEqual(Realtime.parse(#"{"type":"response.function_call_arguments.done","call_id":"c1","name":"click","arguments":"{\"x\":1,\"y\":2}"}"#),
                       .toolCall(callID: "c1", name: "click", arguments: #"{"x":1,"y":2}"#))
        XCTAssertEqual(Realtime.parse(#"{"type":"response.output_audio.delta","delta":"AQID"}"#), .audio(Data([1, 2, 3])))
        XCTAssertEqual(Realtime.parse(#"{"type":"error","error":{"message":"bad key"}}"#), .error("bad key"))
        XCTAssertEqual(Realtime.parse(#"{"type":"response.done","response":{"status":"cancelled"}}"#), .responseDone(status: "cancelled"))
        XCTAssertEqual(Realtime.parse("not json"), .error("Unreadable message from the server."))
    }
}
