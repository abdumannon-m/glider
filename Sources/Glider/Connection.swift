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

/// The OpenAI key lives in the login Keychain, never in a file.
enum KeyStore {
    private static let service = "app.glider.openai"
    private static let account = "default"

    static func load() -> String? {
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
    static func save(_ key: String) -> Bool {
        delete()
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecValueData as String: Data(key.utf8),
        ]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }
}
