import Foundation

/// Supported AI model providers for Glider's Smart mode.
/// All adapters use thin native `URLSession` HTTP calls — zero external SDKs, zero Python daemon.
public enum AIProvider: String, CaseIterable, Codable, Sendable, Identifiable {
    case openai
    case anthropic
    case gemini
    case openrouter
    case ollama
    case lmstudio
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic Claude"
        case .gemini: return "Google Gemini"
        case .openrouter: return "OpenRouter"
        case .ollama: return "Ollama (Local)"
        case .lmstudio: return "LM Studio (Local)"
        case .custom: return "Custom OpenAI-Compatible"
        }
    }

    public var shortName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .gemini: return "Gemini"
        case .openrouter: return "OpenRouter"
        case .ollama: return "Ollama"
        case .lmstudio: return "LM Studio"
        case .custom: return "Custom"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .lmstudio, .custom: return false
        case .openai, .anthropic, .gemini, .openrouter: return true
        }
    }

    public var isLocal: Bool {
        self == .ollama || self == .lmstudio
    }

    public var defaultModel: String {
        switch self {
        case .openai: return "gpt-6-luna"
        case .anthropic: return "claude-haiku-4-5"
        case .gemini: return "gemini-2.5-flash"
        case .openrouter: return "google/gemini-2.5-flash"
        case .ollama: return "qwen2.5vl:7b"
        case .lmstudio: return "local-model"
        case .custom: return "gpt-4o-mini"
        }
    }

    public var defaultDetailModel: String {
        switch self {
        case .openai: return "gpt-6.1-terra"
        case .anthropic: return "claude-sonnet-4-5"
        case .gemini: return "gemini-2.5-pro"
        case .openrouter: return "anthropic/claude-sonnet-4.5"
        case .ollama: return "qwen2.5vl:7b"
        case .lmstudio: return "local-model"
        case .custom: return "gpt-4o"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .lmstudio: return "http://127.0.0.1:1234/v1"
        case .custom: return "http://127.0.0.1:8000/v1"
        }
    }

    public var keychainService: String {
        switch self {
        case .openai: return "app.glider.openai"
        default: return "app.glider.\(rawValue)"
        }
    }

    public var envVarName: String {
        switch self {
        case .openai: return "OPENAI_API_KEY"
        case .anthropic: return "ANTHROPIC_API_KEY"
        case .gemini: return "GEMINI_API_KEY"
        case .openrouter: return "OPENROUTER_API_KEY"
        case .ollama: return "OLLAMA_API_KEY"
        case .lmstudio: return "LMSTUDIO_API_KEY"
        case .custom: return "GLIDER_CUSTOM_API_KEY"
        }
    }

    public var keyPlaceholder: String {
        switch self {
        case .openai: return "sk-…"
        case .anthropic: return "sk-ant-…"
        case .gemini: return "AIza…"
        case .openrouter: return "sk-or-…"
        case .ollama, .lmstudio: return "Optional (not needed for local server)"
        case .custom: return "Optional Bearer token"
        }
    }

    public var privacySummary: String {
        switch self {
        case .ollama, .lmstudio:
            return "Runs locally on your Mac (\(defaultBaseURL)). Screen context and voice commands never leave your computer."
        case .custom:
            return "Sends screen context and commands only to your configured endpoint."
        default:
            return "Simple commands stay local ($0). Unresolved multi-step or visual commands send screen context to \(displayName)."
        }
    }
}

/// Normalized representation of a provider response so the rest of Glider is provider-agnostic.
public struct NormalizedToolCall: Equatable, Sendable {
    public let name: String
    public let argumentsJSON: String

    public init(name: String, argumentsJSON: String) {
        self.name = name
        self.argumentsJSON = argumentsJSON
    }
}

public struct NormalizedReply: Equatable, Sendable {
    public let text: String
    public let toolCalls: [NormalizedToolCall]
    public let inputTokens: Int
    public let outputTokens: Int
    public let cachedTokens: Int

    public init(
        text: String,
        toolCalls: [NormalizedToolCall],
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedTokens: Int = 0
    ) {
        self.text = text
        self.toolCalls = toolCalls
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedTokens = cachedTokens
    }

    /// Converts into the OpenAI Responses output-item shape expected by Glider's existing call parser.
    public var legacyOutput: [[String: Any]] {
        var out: [[String: Any]] = []
        if !text.isEmpty {
            out.append(["type": "message", "content": [["type": "output_text", "text": text]]])
        }
        for call in toolCalls {
            out.append([
                "type": "function_call",
                "name": call.name,
                "arguments": call.argumentsJSON,
            ])
        }
        return out
    }
}

/// Pure JSON codecs translating Glider's internal Responses-style requests and tool definitions
/// to and from Anthropic Messages, Google Gemini, and OpenAI-compatible Chat Completions.
public enum ProviderCodec {
    public static func encodeJSON(_ obj: Any) -> String {
        guard JSONSerialization.isValidJSONObject(obj),
            let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
            let s = String(data: data, encoding: .utf8)
        else { return "{}" }
        return s
    }

    private static func extractBase64JPEG(from dataURL: String) -> (mime: String, data: String)? {
        guard dataURL.hasPrefix("data:"), let comma = dataURL.firstIndex(of: ",") else { return nil }
        let header = String(dataURL[dataURL.index(dataURL.startIndex, offsetBy: 5)..<comma])
        let mime = header.split(separator: ";").first.map(String.init) ?? "image/jpeg"
        let b64 = String(dataURL[dataURL.index(after: comma)...])
        return (mime, b64)
    }

    // MARK: - OpenAI-Compatible Chat Completions (OpenRouter, Ollama, LM Studio, Custom)

    public static func buildChatCompletionsBody(
        model: String,
        input: [[String: Any]],
        instructions: String,
        tools: [[String: Any]],
        maxTokens: Int
    ) -> [String: Any] {
        var contentParts: [[String: Any]] = []
        for item in input {
            let kind = item["type"] as? String ?? ""
            if kind == "input_text", let text = item["text"] as? String {
                contentParts.append(["type": "text", "text": text])
            } else if kind == "input_image", let url = item["image_url"] as? String {
                contentParts.append([
                    "type": "image_url",
                    "image_url": ["url": url],
                ])
            }
        }

        let userContent: Any =
            (contentParts.count == 1 && (contentParts[0]["type"] as? String) == "text")
            ? (contentParts[0]["text"] as? String ?? "")
            : contentParts

        var messages: [[String: Any]] = []
        if !instructions.isEmpty {
            messages.append(["role": "system", "content": instructions])
        }
        messages.append(["role": "user", "content": userContent])

        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "max_tokens": maxTokens,
            "temperature": 0.1,
        ]
        if !tools.isEmpty {
            let mapped: [[String: Any]] = tools.compactMap { t in
                guard let name = t["name"] as? String else { return nil }
                var fn: [String: Any] = ["name": name]
                if let desc = t["description"] as? String { fn["description"] = desc }
                if let params = t["parameters"] as? [String: Any] { fn["parameters"] = params }
                return ["type": "function", "function": fn]
            }
            if !mapped.isEmpty {
                body["tools"] = mapped
                body["tool_choice"] = "auto"
            }
        }
        return body
    }

    public static func parseChatCompletionsReply(_ json: [String: Any]) -> NormalizedReply? {
        guard let choices = json["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any]
        else { return nil }

        var text = ""
        if let s = message["content"] as? String {
            text = s
        } else if let parts = message["content"] as? [[String: Any]] {
            text = parts.compactMap { $0["text"] as? String }.joined()
        }

        var calls: [NormalizedToolCall] = []
        if let rawCalls = message["tool_calls"] as? [[String: Any]] {
            for tc in rawCalls {
                guard let fn = tc["function"] as? [String: Any],
                    let name = fn["name"] as? String
                else { continue }
                let args: String
                if let s = fn["arguments"] as? String {
                    args = s
                } else if let dict = fn["arguments"] as? [String: Any] {
                    args = encodeJSON(dict)
                } else {
                    args = "{}"
                }
                calls.append(NormalizedToolCall(name: name, argumentsJSON: args))
            }
        }

        let usage = json["usage"] as? [String: Any] ?? [:]
        let inputTokens = usage["prompt_tokens"] as? Int ?? usage["input_tokens"] as? Int ?? 0
        let outputTokens = usage["completion_tokens"] as? Int ?? usage["output_tokens"] as? Int ?? 0
        let promptDetails = usage["prompt_tokens_details"] as? [String: Any] ?? [:]
        let cached = promptDetails["cached_tokens"] as? Int ?? 0
        return NormalizedReply(
            text: text, toolCalls: calls, inputTokens: inputTokens, outputTokens: outputTokens, cachedTokens: cached)
    }

    // MARK: - Anthropic Messages API

    public static func buildAnthropicBody(
        model: String,
        input: [[String: Any]],
        instructions: String,
        tools: [[String: Any]],
        maxTokens: Int
    ) -> [String: Any] {
        var content: [[String: Any]] = []
        for item in input {
            let kind = item["type"] as? String ?? ""
            if kind == "input_text", let text = item["text"] as? String {
                content.append(["type": "text", "text": text])
            } else if kind == "input_image", let url = item["image_url"] as? String,
                let decoded = extractBase64JPEG(from: url)
            {
                content.append([
                    "type": "image",
                    "source": [
                        "type": "base64",
                        "media_type": decoded.mime,
                        "data": decoded.data,
                    ],
                ])
            }
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": max(maxTokens, 256),
            "messages": [["role": "user", "content": content]],
        ]
        if !instructions.isEmpty {
            body["system"] = instructions
        }
        if !tools.isEmpty {
            let mapped: [[String: Any]] = tools.compactMap { t in
                guard let name = t["name"] as? String else { return nil }
                var entry: [String: Any] = ["name": name]
                if let desc = t["description"] as? String { entry["description"] = desc }
                entry["input_schema"] = (t["parameters"] as? [String: Any]) ?? ["type": "object", "properties": [:]]
                return entry
            }
            if !mapped.isEmpty {
                body["tools"] = mapped
            }
        }
        return body
    }

    public static func parseAnthropicReply(_ json: [String: Any]) -> NormalizedReply? {
        guard let blocks = json["content"] as? [[String: Any]] else { return nil }
        var texts: [String] = []
        var calls: [NormalizedToolCall] = []
        for block in blocks {
            let kind = block["type"] as? String ?? ""
            if kind == "text", let t = block["text"] as? String {
                texts.append(t)
            } else if kind == "tool_use", let name = block["name"] as? String {
                let inputObj = block["input"] as? [String: Any] ?? [:]
                calls.append(NormalizedToolCall(name: name, argumentsJSON: encodeJSON(inputObj)))
            }
        }
        let usage = json["usage"] as? [String: Any] ?? [:]
        let inputTokens = usage["input_tokens"] as? Int ?? 0
        let outputTokens = usage["output_tokens"] as? Int ?? 0
        let cached = usage["cache_read_input_tokens"] as? Int ?? 0
        return NormalizedReply(
            text: texts.joined(), toolCalls: calls, inputTokens: inputTokens, outputTokens: outputTokens,
            cachedTokens: cached)
    }

    // MARK: - Google Gemini API

    public static func buildGeminiBody(
        input: [[String: Any]],
        instructions: String,
        tools: [[String: Any]],
        maxTokens: Int
    ) -> [String: Any] {
        var parts: [[String: Any]] = []
        for item in input {
            let kind = item["type"] as? String ?? ""
            if kind == "input_text", let text = item["text"] as? String {
                parts.append(["text": text])
            } else if kind == "input_image", let url = item["image_url"] as? String,
                let decoded = extractBase64JPEG(from: url)
            {
                parts.append([
                    "inline_data": [
                        "mime_type": decoded.mime,
                        "data": decoded.data,
                    ]
                ])
            }
        }

        var body: [String: Any] = [
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": [
                "maxOutputTokens": maxTokens,
                "temperature": 0.1,
            ],
        ]
        if !instructions.isEmpty {
            body["systemInstruction"] = ["parts": [["text": instructions]]]
        }
        if !tools.isEmpty {
            let decls: [[String: Any]] = tools.compactMap { t in
                guard let name = t["name"] as? String else { return nil }
                var d: [String: Any] = ["name": name]
                if let desc = t["description"] as? String { d["description"] = desc }
                if let params = t["parameters"] as? [String: Any] {
                    d["parameters"] = sanitizeGeminiSchema(params)
                }
                return d
            }
            if !decls.isEmpty {
                body["tools"] = [["functionDeclarations": decls]]
            }
        }
        return body
    }

    /// Removes JSON Schema keywords Gemini rejects (`additionalProperties`, unsupported types) recursively.
    private static func sanitizeGeminiSchema(_ schema: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in schema {
            if k == "additionalProperties" { continue }
            if k == "properties", let props = v as? [String: Any] {
                var cleanProps: [String: Any] = [:]
                for (pk, pv) in props {
                    if let sub = pv as? [String: Any] {
                        cleanProps[pk] = sanitizeGeminiSchema(sub)
                    } else {
                        cleanProps[pk] = pv
                    }
                }
                out[k] = cleanProps
            } else if k == "items", let sub = v as? [String: Any] {
                out[k] = sanitizeGeminiSchema(sub)
            } else if k == "enum", let arr = v as? [Any] {
                // Gemini requires string enum values; if numeric enum (e.g. [1, 2]), omit enum constraint safely.
                if arr.allSatisfy({ $0 is String }) {
                    out[k] = arr
                }
            } else {
                out[k] = v
            }
        }
        return out
    }

    public static func parseGeminiReply(_ json: [String: Any]) -> NormalizedReply? {
        guard let candidates = json["candidates"] as? [[String: Any]],
            let first = candidates.first,
            let content = first["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]]
        else { return nil }

        var texts: [String] = []
        var calls: [NormalizedToolCall] = []
        for part in parts {
            if let t = part["text"] as? String {
                texts.append(t)
            } else if let fc = part["functionCall"] as? [String: Any],
                let name = fc["name"] as? String
            {
                let argsObj = fc["args"] as? [String: Any] ?? [:]
                calls.append(NormalizedToolCall(name: name, argumentsJSON: encodeJSON(argsObj)))
            }
        }
        let usage = json["usageMetadata"] as? [String: Any] ?? [:]
        let inputTokens = usage["promptTokenCount"] as? Int ?? 0
        let outputTokens = usage["candidatesTokenCount"] as? Int ?? 0
        let cached = usage["cachedContentTokenCount"] as? Int ?? 0
        return NormalizedReply(
            text: texts.joined(), toolCalls: calls, inputTokens: inputTokens, outputTokens: outputTokens,
            cachedTokens: cached)
    }
}
