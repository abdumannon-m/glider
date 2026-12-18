import Foundation
import XCTest
@testable import GliderCore

final class V10Tests: XCTestCase {
    func testProviderMetadataAndLocalFlags() {
        XCTAssertTrue(AIProvider.ollama.isLocal)
        XCTAssertTrue(AIProvider.lmstudio.isLocal)
        XCTAssertFalse(AIProvider.ollama.requiresAPIKey)
        XCTAssertFalse(AIProvider.lmstudio.requiresAPIKey)
        XCTAssertTrue(AIProvider.openai.requiresAPIKey)
        XCTAssertTrue(AIProvider.anthropic.requiresAPIKey)
        XCTAssertTrue(AIProvider.gemini.requiresAPIKey)
        XCTAssertTrue(AIProvider.openrouter.requiresAPIKey)
        XCTAssertEqual(AIProvider.openai.keychainService, "app.glider.openai")
        XCTAssertEqual(AIProvider.anthropic.keychainService, "app.glider.anthropic")
        XCTAssertEqual(AIProvider.gemini.envVarName, "GEMINI_API_KEY")
    }

    func testAnthropicCodecRoundTripWithToolsAndImage() {
        let input: [[String: Any]] = [
            ["type": "input_text", "text": "Click Search"],
            ["type": "input_image", "image_url": "data:image/jpeg;base64,AAAA"],
        ]
        let tools: [[String: Any]] = [[
            "type": "function",
            "name": "click_element",
            "description": "Click an element",
            "parameters": ["type": "object", "properties": ["id": ["type": "integer"]], "required": ["id"]],
        ]]
        let body = ProviderCodec.buildAnthropicBody(
            model: "claude-haiku-4-5", input: input, instructions: "Be helpful", tools: tools, maxTokens: 400)
        XCTAssertEqual(body["model"] as? String, "claude-haiku-4-5")
        XCTAssertEqual(body["system"] as? String, "Be helpful")
        let messages = body["messages"] as? [[String: Any]]
        let content = messages?.first?["content"] as? [[String: Any]]
        XCTAssertEqual(content?.count, 2)
        XCTAssertEqual(content?.last?["type"] as? String, "image")

        let fakeResponse: [String: Any] = [
            "content": [
                ["type": "text", "text": "Clicking Search."],
                ["type": "tool_use", "id": "tu_1", "name": "click_element", "input": ["id": 7, "done": true]],
            ],
            "usage": ["input_tokens": 500, "output_tokens": 60, "cache_read_input_tokens": 100],
        ]
        let parsed = ProviderCodec.parseAnthropicReply(fakeResponse)
        XCTAssertEqual(parsed?.text, "Clicking Search.")
        XCTAssertEqual(parsed?.toolCalls.count, 1)
        XCTAssertEqual(parsed?.toolCalls.first?.name, "click_element")
        XCTAssertTrue(parsed?.toolCalls.first?.argumentsJSON.contains("\"id\":7") == true)
        XCTAssertEqual(parsed?.inputTokens, 500)
        XCTAssertEqual(parsed?.cachedTokens, 100)
    }

    func testGeminiCodecSanitizesSchemaAndParsesFunctionCall() {
        let tools: [[String: Any]] = [[
            "type": "function",
            "name": "click_element",
            "description": "Click item",
            "parameters": [
                "type": "object",
                "additionalProperties": false,
                "properties": [
                    "id": ["type": "integer"],
                    "count": ["type": "integer", "enum": [1, 2]],
                ],
                "required": ["id"],
            ],
        ]]
        let body = ProviderCodec.buildGeminiBody(
            input: [["type": "input_text", "text": "Open settings"]],
            instructions: "Guide the user",
            tools: tools,
            maxTokens: 300)
        let decls = ((body["tools"] as? [[String: Any]])?.first?["functionDeclarations"] as? [[String: Any]])
        let params = decls?.first?["parameters"] as? [String: Any]
        XCTAssertNil(params?["additionalProperties"])
        let props = params?["properties"] as? [String: Any]
        let countProp = props?["count"] as? [String: Any]
        XCTAssertNil(countProp?["enum"])  // numeric enum removed for Gemini compatibility

        let fakeResponse: [String: Any] = [
            "candidates": [[
                "content": [
                    "parts": [
                        ["text": "Opening settings."],
                        ["functionCall": ["name": "click_element", "args": ["id": 4]]],
                    ]
                ]
            ]],
            "usageMetadata": ["promptTokenCount": 320, "candidatesTokenCount": 42],
        ]
        let parsed = ProviderCodec.parseGeminiReply(fakeResponse)
        XCTAssertEqual(parsed?.text, "Opening settings.")
        XCTAssertEqual(parsed?.toolCalls.first?.name, "click_element")
        XCTAssertEqual(parsed?.inputTokens, 320)
        XCTAssertEqual(parsed?.outputTokens, 42)
    }

    func testOpenAICompatibleChatCompletionsCodec() {
        let body = ProviderCodec.buildChatCompletionsBody(
            model: "qwen2.5vl:7b",
            input: [["type": "input_text", "text": "Summarize"]],
            instructions: "System prompt",
            tools: [],
            maxTokens: 256)
        XCTAssertEqual(body["model"] as? String, "qwen2.5vl:7b")
        let messages = body["messages"] as? [[String: Any]]
        XCTAssertEqual(messages?.count, 2)

        let fakeResp: [String: Any] = [
            "choices": [[
                "message": [
                    "content": "Here is your summary.",
                    "tool_calls": [[
                        "id": "call_1",
                        "type": "function",
                        "function": ["name": "answer_user", "arguments": "{\"answer\":\"Done\"}"],
                    ]],
                ]
            ]],
            "usage": ["prompt_tokens": 120, "completion_tokens": 25],
        ]
        let parsed = ProviderCodec.parseChatCompletionsReply(fakeResp)
        XCTAssertEqual(parsed?.text, "Here is your summary.")
        XCTAssertEqual(parsed?.toolCalls.first?.name, "answer_user")
        XCTAssertEqual(parsed?.legacyOutput.count, 2)
    }

    func testExecutionModesAndGuideCalloutParsing() {
        XCTAssertTrue(ExecutionMode.dryRun.isReadOnly)
        XCTAssertTrue(ExecutionMode.guide.isReadOnly)
        XCTAssertFalse(ExecutionMode.drive.isReadOnly)
        XCTAssertFalse(ExecutionMode.background.isReadOnly)

        XCTAssertTrue(ExecutionMode.looksLikeGuideQuestion("How do I export a PDF?"))
        XCTAssertTrue(ExecutionMode.looksLikeGuideQuestion("Where is the share button?"))
        XCTAssertTrue(ExecutionMode.looksLikeGuideQuestion("Покажи где настройки"))
        XCTAssertFalse(ExecutionMode.looksLikeGuideQuestion("Open Safari"))

        let callout = GuideCallout.parse(argumentsJSON: #"{"id": 12, "style": "arrow", "label": "Click Export here"}"#)
        XCTAssertEqual(callout, GuideCallout(elementID: 12, style: .arrow, label: "Click Export here"))
    }

    func testHotkeyConfigDisplayAndPresets() {
        XCTAssertEqual(HotkeyConfig.defaultToggle.displayString, "⌃⌥Space")
        let ptt = HotkeyConfig(keyCode: HotkeyConfig.spaceKeyCode, modifiers: HotkeyConfig.controlMask, isPushToTalk: true)
        XCTAssertEqual(ptt.displayString, "⌃Space")
        XCTAssertTrue(ptt.isValid)
        XCTAssertFalse(HotkeyConfig(keyCode: 49, modifiers: 0).isValid)
        XCTAssertGreaterThanOrEqual(HotkeyConfig.presets.count, 5)
    }

    func testAppNotesStoreScopingCapsAndPersistence() throws {
        var store = AppNotesStore()
        XCTAssertTrue(store.addNote("Sign emails with 'Best, Sam'", forApp: "Mail"))
        XCTAssertTrue(store.addNote("Keep replies concise", forApp: "mail"))
        XCTAssertEqual(store.notes(forBundle: "com.apple.mail", appName: "Mail").count, 2)
        XCTAssertEqual(store.notes(forBundle: "com.apple.Safari", appName: "Safari").count, 0)

        let prompt = store.promptBlock(forBundle: "com.apple.mail", appName: "Mail", enabled: true)
        XCTAssertTrue(prompt?.contains("Sign emails with 'Best, Sam'") == true)
        XCTAssertTrue(prompt?.contains("never bypass confirmations") == true)
        XCTAssertNil(store.promptBlock(forBundle: "com.apple.mail", appName: "Mail", enabled: false))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("glider-notes-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try store.save(to: tmp)
        let loaded = AppNotesStore.load(from: tmp)
        XCTAssertEqual(loaded, store)
    }

    func testMCPProtocolPreservesIntIDsAndBooleans() {
        let req1 = MCPProtocol.parseRequest(line: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#)
        XCTAssertEqual(req1?.id, .int(1))
        XCTAssertEqual(req1?.method, "initialize")

        let req2 = MCPProtocol.parseRequest(
            line: #"{"jsonrpc":"2.0","id":"abc","method":"tools/call","params":{"name":"glider_act","arguments":{"command":"Open Safari","dry_run":true}}}"#
        )
        XCTAssertEqual(req2?.id, .string("abc"))
        XCTAssertEqual(req2?.params["name"]?.stringValue, "glider_act")
        XCTAssertEqual(req2?.params["arguments"]?.objectValue?["dry_run"]?.boolValue, true)

        let encoded = MCPProtocol.encodeResult(id: req1?.id, result: MCPProtocol.initializeResult())
        XCTAssertTrue(encoded.contains("\"id\":1"))
        XCTAssertFalse(encoded.contains("\"id\":true"))
        XCTAssertEqual(MCPProtocol.toolDefinitions().count, 6)
    }
}
