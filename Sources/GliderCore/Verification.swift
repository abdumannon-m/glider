import Foundation

/// A changed address can be a sign-in prompt or an unrelated tab.
extension PageLinks {
    public static func matchesDestination(_ target: URL, observed: URL?) -> Bool {
        guard let observed else { return false }
        if target == observed { return true }
        guard let wanted = URLComponents(url: target, resolvingAgainstBaseURL: false),
            let actual = URLComponents(url: observed, resolvingAgainstBaseURL: false),
            let host = wanted.host, actual.host?.lowercased() == host.lowercased(),
            wanted.scheme == actual.scheme || (wanted.scheme == "http" && actual.scheme == "https"),
            wanted.port == actual.port, wanted.user == actual.user, wanted.password == actual.password,
            wanted.fragment == nil || wanted.fragment == actual.fragment
        else { return false }
        func path(_ c: URLComponents) -> String {
            let p = c.percentEncodedPath
            return p.hasSuffix("/") ? String(p.dropLast()) : p
        }
        guard path(wanted) == path(actual) else { return false }
        // Treat '+' as a space only before percent decoding. A literal %2B in C++ must survive.
        func items(_ c: URLComponents) -> [URLQueryItem] {
            var decoded = c
            decoded.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
            return decoded.queryItems ?? []
        }
        let expected = items(wanted), seen = items(actual)
        return Set(expected.map(\.name)).allSatisfy { key in
            expected.filter { $0.name == key } == seen.filter { $0.name == key }
        }
    }
}

/// An exact visible control label, scoped to one window. Incomplete scans cannot prove absence.
public struct ControlWait: Equatable, Sendable {
    public let label: String
    public let appearing: Bool
    private var seen = false
    private var stable = 0

    public init?(_ command: String) {
        let text = command.trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        let low = text.lowercased()
        guard low.hasPrefix("wait for "),
            let suffix = [" to appear", " to disappear"].first(where: { low.hasSuffix($0) })
        else { return nil }
        label = String(text.dropFirst(9).dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " “\"”"))
        guard !Request.normalize(label).isEmpty, label.count <= 180 else { return nil }
        appearing = suffix == " to appear"
    }

    public mutating func observe(labels: [String], complete: Bool) -> Bool {
        let target = Request.normalize(label)
        let present = labels.contains { Request.normalize($0) == target }
        seen = seen || present
        let matches = appearing ? present : seen && complete && !present
        stable = matches ? stable + 1 : 0
        return stable >= 2
    }
}
