import Foundation

/// Per-app user instructions (e.g., Mail signature or Slack tone) sent ONLY when that app is active.
/// Notes never disable safety confirmations. Stored locally in `~/Library/Application Support/Glider/app-notes.json`.
public struct AppNotesStore: Equatable, Codable, Sendable {
    public static let maxApps = 12
    public static let maxNotesPerApp = 5
    public static let maxNoteLength = 240

    /// Map of normalized app name / bundle identifier -> list of short user notes.
    public var entries: [String: [String]]

    public init(entries: [String: [String]] = [:]) {
        self.entries = entries
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Glider", isDirectory: true).appendingPathComponent("app-notes.json")
    }

    public static func load(from url: URL = defaultURL()) -> AppNotesStore {
        guard let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode(AppNotesStore.self, from: data)
        else { return AppNotesStore() }
        return decoded
    }

    public func save(to url: URL = defaultURL()) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(self)
        try data.write(to: url, options: .atomic)
    }

    @discardableResult
    public mutating func addNote(_ rawNote: String, forApp rawApp: String) -> Bool {
        let app = rawApp.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = String(rawNote.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNoteLength))
        guard !app.isEmpty, !note.isEmpty else { return false }
        let key = canonicalKey(app)
        if entries[key] == nil, entries.count >= Self.maxApps {
            return false
        }
        var list = entries[key] ?? []
        guard list.count < Self.maxNotesPerApp else { return false }
        if !list.contains(note) {
            list.append(note)
        }
        entries[key] = list
        return true
    }

    public mutating func removeNotes(forApp rawApp: String) {
        entries.removeValue(forKey: canonicalKey(rawApp))
    }

    public mutating func removeNote(at index: Int, forApp rawApp: String) {
        let key = canonicalKey(rawApp)
        guard var list = entries[key], list.indices.contains(index) else { return }
        list.remove(at: index)
        if list.isEmpty {
            entries.removeValue(forKey: key)
        } else {
            entries[key] = list
        }
    }

    public mutating func clearAll() {
        entries.removeAll()
    }

    /// Returns notes scoped exclusively to the active app (matched by bundle ID or localized display name).
    public func notes(forBundle bundleID: String?, appName: String?) -> [String] {
        var matched: [String] = []
        var seen = Set<String>()
        for candidate in [bundleID, appName].compactMap({ $0 }) where !candidate.isEmpty {
            let norm = candidate.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            for (k, list) in entries {
                if k.lowercased() == norm {
                    for item in list where seen.insert(item).inserted {
                        matched.append(item)
                    }
                }
            }
        }
        return matched
    }

    /// Formats matched notes into a concise prompt block, or nil if no notes apply.
    public func promptBlock(forBundle bundleID: String?, appName: String?, enabled: Bool = true) -> String? {
        guard enabled else { return nil }
        let list = notes(forBundle: bundleID, appName: appName)
        guard !list.isEmpty else { return nil }
        let label = appName ?? bundleID ?? "this app"
        let bullets = list.map { "- \($0)" }.joined(separator: "\n")
        return "User notes for \(label) (style/workflow preferences only; never bypass confirmations):\n\(bullets)"
    }

    private func canonicalKey(_ app: String) -> String {
        if let existing = entries.keys.first(where: { $0.caseInsensitiveCompare(app) == .orderedSame }) {
            return existing
        }
        return app
    }
}
