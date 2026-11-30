import AppKit
import SwiftUI
import PipitCore

@MainActor final class NoteStore: ObservableObject {
    @Published var notes: [Note] = []
    @Published var error: String?
    @Published private(set) var composerID: UUID?
    var editing: UUID?
    private var file: NoteFile
    private var draftFile: URL
    private let defaults: UserDefaults
    @Published var archiveAfter: RetentionDuration {
        didSet { defaults.set(archiveAfter.rawValue, forKey: "archiveAfter"); sweep() }
    }
    @Published var flushAfter: RetentionDuration {
        didSet { defaults.set(flushAfter.rawValue, forKey: "flushAfter"); sweep() }
    }
    var storageDirectory: URL { file.url.deletingLastPathComponent() }
    private var writable = true
    private var savedNotesData: Data?
    private var savedDraftData: Data?
    init(fileURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        archiveAfter = defaults.string(forKey: "archiveAfter").flatMap(RetentionDuration.init(rawValue:)) ?? .week
        flushAfter = defaults.string(forKey: "flushAfter").flatMap(RetentionDuration.init(rawValue:)) ?? .week
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pipit")
        let savedDirectory = defaults.string(forKey: "notesDirectory").map { URL(fileURLWithPath: $0, isDirectory: true) }
        file = NoteFile(url: fileURL ?? (savedDirectory ?? root).appendingPathComponent("notes.json"))
        draftFile = file.url.deletingLastPathComponent().appendingPathComponent("draft.json")
        do {
            savedNotesData = try Self.existingData(at: file.url)
            notes = try savedNotesData.map(NoteFile.decode) ?? []
            savedDraftData = try Self.existingData(at: draftFile)
            if let data = savedDraftData {
                let id = try JSONDecoder().decode(UUID.self, from: data)
                if notes.contains(where: { $0.id == id && $0.clearedAt == nil }) { composerID = id }
            }
        }
        catch { self.error = "Could not read saved notes. The original file has been preserved: \(error.localizedDescription)"; writable = false }
    }
    func beginSession() {
        sweep()
        if let id = composerID, notes.contains(where: { $0.id == id && $0.clearedAt == nil }) { editing = id }
        else { newDraft() }
    }
    func newDraft(_ text: String = "") {
        // Reuse a blank composer instead of leaving empty cards in the stack.
        if let id = composerID, let note = notes.first(where: { $0.id == id }),
           note.clearedAt == nil, !note.pinned, note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !text.isEmpty { update(id, text: text) }
            editing = id
            return
        }
        let note = Note(text: text)
        notes.insert(note, at: 0); composerID = note.id; editing = note.id; save()
    }
    func edit(_ id: UUID) {
        guard notes.contains(where: { $0.id == id && $0.clearedAt == nil }) else { return }
        editing = id
    }
    @discardableResult func submit(_ id: UUID) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.clearedAt == nil }),
              !notes[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let previousNotes = notes
        let previousComposer = composerID
        let previousEditing = editing
        notes[i].lastUsed = Date()
        if id == composerID {
            let draft = Note()
            notes.insert(draft, at: 0)
            composerID = draft.id
        }
        editing = composerID
        guard persist() else {
            notes = previousNotes; composerID = previousComposer; editing = previousEditing
            return false
        }
        return true
    }
    func save() { _ = persist() }
    private func persist() -> Bool {
        guard writable else { return false }
        do {
            guard try Self.existingData(at: file.url) == savedNotesData,
                  try Self.existingData(at: draftFile) == savedDraftData else {
                throw NSError(domain: "Pipit", code: 3, userInfo: [NSLocalizedDescriptionKey:
                    "The note files changed outside Pipit. Your edits remain in memory. Preserve them before reopening Pipit to load the changed files."])
            }
            savedNotesData = try file.save(notes)
            if let composerID {
                let data = try JSONEncoder().encode(composerID)
                try data.write(to: draftFile, options: .atomic)
                savedDraftData = data
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: draftFile.path)
            } else if FileManager.default.fileExists(atPath: draftFile.path) {
                try FileManager.default.removeItem(at: draftFile)
                savedDraftData = nil
            }
            error = nil; return true
        }
        catch { self.error = "Could not save notes: \(error.localizedDescription)"; return false }
    }
    private static func existingData(at url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }
    @discardableResult func add(_ text: String = "", edit: Bool = true) -> UUID {
        let note = Note(text: text); notes.insert(note, at: 0)
        if edit { editing = note.id }
        save(); return note.id
    }
    func update(_ id: UUID, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].text = text; notes[i].lastUsed = Date(); save()
    }
    func touch(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.clearedAt == nil }) else { return }
        notes[i].lastUsed = Date(); save()
    }
    func pin(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].pinned.toggle(); notes[i].lastUsed = Date(); save()
    }
    func copy(_ id: UUID, clear: Bool = false) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(notes[i].text, forType: .string)
        notes[i].lastUsed = Date()
        if clear { notes[i].clearedAt = Date() }
        save()
    }
    func clear(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].clearedAt = Date(); save()
    }
    func restore(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].clearedAt = nil; notes[i].lastUsed = Date()
        let restored = notes.remove(at: i); notes.insert(restored, at: 0); save()
    }
    func sweep() {
        notes = Retention.sweep(notes, now: Date(), editing: editing, archiveAfter: archiveAfter, flushAfter: flushAfter, protected: Set([composerID].compactMap { $0 }))
        save()
    }

    func moveStorage(to directory: URL) throws {
        let directory = directory.standardizedFileURL.resolvingSymlinksInPath()
        guard directory.path != storageDirectory.standardizedFileURL.resolvingSymlinksInPath().path else { return }
        let destination = directory.appendingPathComponent("notes.json")
        let destinationDraft = directory.appendingPathComponent("draft.json")
        let manager = FileManager.default
        guard !manager.fileExists(atPath: destination.path), !manager.fileExists(atPath: destinationDraft.path) else {
            throw NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "This folder already contains Pipit note files. Choose an empty folder to avoid overwriting notes."])
        }
        guard persist() else {
            throw NSError(domain: "Pipit", code: 2, userInfo: [NSLocalizedDescriptionKey: error ?? "Could not save current notes."])
        }
        // Copy both files before switching. Roll back partial copies if the destination is unwritable.
        var copied: [URL] = []
        do {
            try manager.copyItem(at: file.url, to: destination); copied.append(destination)
            if manager.fileExists(atPath: draftFile.path) {
                try manager.copyItem(at: draftFile, to: destinationDraft); copied.append(destinationDraft)
            }
        } catch {
            for url in copied { try? manager.removeItem(at: url) }
            throw error
        }
        let originals = [file.url, draftFile]
        file = NoteFile(url: destination); draftFile = destinationDraft
        defaults.set(directory.path, forKey: "notesDirectory")
        objectWillChange.send()
        for url in originals where manager.fileExists(atPath: url.path) {
            do { try manager.removeItem(at: url) }
            catch { self.error = "Notes moved successfully, but an original backup could not be removed at \(url.path): \(error.localizedDescription)" }
        }
    }
    func dismiss() {
        editing = nil
        notes.removeAll { $0.id != composerID && !$0.pinned && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        sweep()
    }
}
