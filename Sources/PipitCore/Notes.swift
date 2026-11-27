import Foundation

public struct Note: Identifiable, Codable, Equatable {
    public let id: UUID
    public var text: String
    public var pinned: Bool
    public var lastUsed: Date
    public var clearedAt: Date?
    public init(id: UUID = UUID(), text: String = "", pinned: Bool = false, now: Date = Date()) {
        self.id = id; self.text = text; self.pinned = pinned; self.lastUsed = now
    }
}

public enum Retention {
    public static let interval: TimeInterval = 7 * 24 * 60 * 60
    public static func sweep(_ notes: [Note], now: Date, editing: UUID? = nil) -> [Note] {
        notes.compactMap { original in
            var note = original
            guard note.id != editing else { return note }
            if let cleared = note.clearedAt {
                return now.timeIntervalSince(cleared) >= interval ? nil : note
            }
            if !note.pinned && now.timeIntervalSince(note.lastUsed) >= interval {
                // Start recovery when clearing actually happens, including after a long absence.
                note.clearedAt = now
            }
            return note
        }
    }
}

public struct NoteFile {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> [Note] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Note].self, from: Data(contentsOf: url))
    }
    public func save(_ notes: [Note]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(notes).write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public enum OCRText {
    public static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"!?\[[^\]\n]*\]\(\s*(?:\./)?(?:image|img)[_-]?\d+\.(?:png|jpe?g|webp)\s*\)"#,
                                  with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func shouldCopy(startedAt: Int, current: Int) -> Bool { startedAt == current }
}
