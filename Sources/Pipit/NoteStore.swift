import AppKit
import SwiftUI
import PipitCore

@MainActor final class NoteStore: ObservableObject {
    @Published var notes: [Note] = []
    @Published var error: String?
    @Published private(set) var composerID: UUID?
    var editing: UUID?
    private let file: NoteFile
    private let draftFile: URL
    private var writable = true
    init(fileURL: URL? = nil) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pipit")
        file = NoteFile(url: fileURL ?? root.appendingPathComponent("notes.json"))
        draftFile = file.url.deletingLastPathComponent().appendingPathComponent("draft.json")
        do {
            notes = try file.load()
            if let data = try? Data(contentsOf: draftFile),
               let id = try? JSONDecoder().decode(UUID.self, from: data),
               notes.contains(where: { $0.id == id && $0.clearedAt == nil }) { composerID = id }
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
        notes[i].lastUsed = Date()
        guard persist() else { return false }
        if id == composerID { newDraft() }
        else { editing = composerID }
        return true
    }
    func save() { _ = persist() }
    private func persist() -> Bool {
        guard writable else { return false }
        do {
            try file.save(notes)
            if let composerID {
                try JSONEncoder().encode(composerID).write(to: draftFile, options: .atomic)
            } else if FileManager.default.fileExists(atPath: draftFile.path) {
                try FileManager.default.removeItem(at: draftFile)
            }
            error = nil; return true
        }
        catch { self.error = "Could not save notes: \(error.localizedDescription)"; return false }
    }
    @discardableResult func add(_ text: String = "") -> UUID {
        let note = Note(text: text); notes.insert(note, at: 0); editing = note.id; save(); return note.id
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
    func sweep() { notes = Retention.sweep(notes, now: Date(), editing: editing); save() }
    func dismiss() {
        editing = nil
        notes.removeAll { $0.id != composerID && !$0.pinned && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        sweep()
    }
}
