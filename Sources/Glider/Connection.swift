import Foundation
import GliderCore
import Security

/// The WebSocket to OpenAI's Realtime API.
final class RealtimeConnection: NSObject, URLSessionWebSocketDelegate {
    private var task: URLSessionWebSocketTask?
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    var onEvent: ((String) -> Void)?
    var onClose: ((String?) -> Void)?

    func connect(apiKey: String, model: String) {
        var request = URLRequest(url: Realtime.url(model: model))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 16 * 1024 * 1024
        self.task = task
        task.resume()
        receive()
    }

    func send(_ message: [String: Any]) {
        task?.send(.string(Realtime.encode(message))) { [weak self] error in
            if let error { self?.onClose?(error.localizedDescription) }
        }
    }

    func close() {
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session.invalidateAndCancel()
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(.string(let text)):
                self.onEvent?(text)
                self.receive()
            case .success(.data(let data)):
                self.onEvent?(String(decoding: data, as: UTF8.self))
                self.receive()
            case .failure(let error):
                if self.task != nil { self.onClose?(error.localizedDescription) }
            @unknown default:
                self.receive()
            }
        }
    }

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?
    ) {
        let why = reason.flatMap { String(data: $0, encoding: .utf8) }
        onClose?(closeCode == .normalClosure ? nil : (why ?? "Connection closed (\(closeCode.rawValue))."))
    }
}

/// Provider API keys live in the login Keychain, never in a file.
/// Falls back to standard environment variables (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, etc.) for CLI/MCP runs.
enum KeyStore {
    private static let account = "default"

    static func load(for provider: AIProvider = .openai) -> String? {
        if let kc = loadKeychain(service: provider.keychainService), !kc.isEmpty {
            return kc
        }
        if let env = ProcessInfo.processInfo.environment[provider.envVarName]?.trimmingCharacters(in: .whitespacesAndNewlines),
            !env.isEmpty
        {
            return env
        }
        return nil
    }

    /// Checks whether a key is available (Keychain item exists OR env var set) WITHOUT triggering a Keychain secret prompt.
    static func hasKey(for provider: AIProvider = .openai) -> Bool {
        if let env = ProcessInfo.processInfo.environment[provider.envVarName]?.trimmingCharacters(in: .whitespacesAndNewlines),
            !env.isEmpty
        {
            return true
        }
        return hasKeychainKey(for: provider)
    }

    static func hasKeychainKey(for provider: AIProvider = .openai) -> Bool {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: provider.keychainService,
            kSecAttrAccount as String: account, kSecReturnAttributes as String: true,
        ]
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
    }

    private static func loadKeychain(service: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ key: String, for provider: AIProvider = .openai) -> Bool {
        delete(for: provider)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: provider.keychainService,
            kSecAttrAccount as String: account, kSecValueData as String: Data(key.utf8),
        ]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(for provider: AIProvider = .openai) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: provider.keychainService,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }
}
