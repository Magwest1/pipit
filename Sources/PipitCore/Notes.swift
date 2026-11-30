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

public enum RetentionDuration: String, CaseIterable {
    case hour = "1h", halfDay = "12h", day = "1d", week = "7d"
    case month = "30d", quarter = "90d", year = "1y", never = "Never"

    public var interval: TimeInterval? {
        switch self {
        case .hour: return 3600
        case .halfDay: return 12 * 3600
        case .day: return 86400
        case .week: return 7 * 86400
        case .month: return 30 * 86400
        case .quarter: return 90 * 86400
        case .year: return 365 * 86400
        case .never: return nil
        }
    }
}

public enum Retention {
    public static let interval: TimeInterval = 7 * 24 * 60 * 60
    public static func sweep(_ notes: [Note], now: Date, editing: UUID? = nil,
                             archiveAfter: RetentionDuration = .week,
                             flushAfter: RetentionDuration = .week, protected: Set<UUID> = []) -> [Note] {
        notes.compactMap { original in
            var note = original
            guard note.id != editing, !protected.contains(note.id) else { return note }
            if let cleared = note.clearedAt {
                return flushAfter.interval.map { now.timeIntervalSince(cleared) >= $0 } == true ? nil : note
            }
            if !note.pinned, let interval = archiveAfter.interval, now.timeIntervalSince(note.lastUsed) >= interval {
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
        return try Self.decode(Data(contentsOf: url))
    }
    public static func decode(_ data: Data) throws -> [Note] {
        let notes = try JSONDecoder().decode([Note].self, from: data)
        guard Set(notes.map(\.id)).count == notes.count else { throw CocoaError(.fileReadCorruptFile) }
        return notes
    }
    @discardableResult public func save(_ notes: [Note]) throws -> Data {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(notes)
        try data.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return data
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
