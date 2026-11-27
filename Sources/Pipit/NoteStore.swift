import AppKit
import SwiftUI
import PipitCore

@MainActor final class NoteStore: ObservableObject {
    @Published var notes: [Note] = []
    @Published var error: String?
    var editing: UUID?
    private let file: NoteFile
    private var writable = true
    init() {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pipit")
        file = NoteFile(url: root.appendingPathComponent("notes.json"))
        do { notes = try file.load() }
        catch { self.error = "Could not read saved notes. The original file has been preserved: \(error.localizedDescription)"; writable = false }
    }
    func save() {
        guard writable else { return }
        do { try file.save(notes); error = nil }
        catch { self.error = "Could not save notes: \(error.localizedDescription)" }
    }
    @discardableResult func add(_ text: String = "") -> UUID {
        let note = Note(text: text); notes.insert(note, at: 0); editing = note.id; save(); return note.id
    }
    func update(_ id: UUID, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].text = text; notes[i].lastUsed = Date(); save()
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
        notes[i].clearedAt = nil; notes[i].lastUsed = Date(); save()
    }
    func sweep() { notes = Retention.sweep(notes, now: Date(), editing: editing); save() }
    func dismiss() {
        editing = nil
        notes.removeAll { !$0.pinned && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        sweep()
    }
}
