import Foundation
import GliderCore
import Security
import LocalAuthentication

/// Separate from API credentials and opt-in debug recordings. Never trigger an unlock prompt.
enum SessionMemory {
    private static var query: [String: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.glider.ai-session.v1",
         kSecAttrAccount as String: "recent",
         kSecUseAuthenticationContext as String: context]
    }
    static func read() -> AISession? {
        var request = query
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(AISession.self, from: data)
    }
    static func save(_ session: AISession) -> Bool {
        if session.count == 0 {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(session) else { return false }
        let update = [kSecValueData as String: data] as CFDictionary
        let status = SecItemUpdate(query as CFDictionary, update)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var add = query
        add.removeValue(forKey: kSecUseAuthenticationContext as String)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

extension Agent {
    func resetSession() {
        sessionScope = nil
        aiSession = AISession()
        persistSession()
    }

    func persistSession() {
        guard fixturePID == nil, rememberSession || sessionStorageError else { return }
        sessionStorageError = !SessionMemory.save(rememberSession ? aiSession : AISession())
    }

    func expireSession() {
        let before = aiSession.count
        aiSession.expire()
        if before != aiSession.count { persistSession() }
    }

    func recentConversationLines(_ config: RouterConfig, _ focus: Focus?) -> [String] {
        guard fixturePID == nil, mode == .budget, let app = focus?.bundle, !app.isEmpty,
              privateModeBundleID.isEmpty, focus?.valid() == true else {
            sessionScope = nil
            return []
        }
        let key = AISession.scope([config.provider.rawValue, config.effectiveBaseURL, config.effectiveModel,
                                   config.effectiveDetailModel, config.apiKey, app])
        sessionScope = (key, app)
        let before = aiSession.count
        let lines = aiSession.context(for: key)
        if before != aiSession.count { persistSession() }
        return lines
    }

    func recordTurnMemory(command: String, outcome: String) {
        guard let (key, app) = sessionScope, !excludeFromSession, mode == .budget, completed > 0 || lastTurnWasAnswer,
              privateModeBundleID.isEmpty, Focus()?.bundle == app,
              aiSession.remember(command, result: outcome, for: key) else { return }
        persistSession()
    }
}
