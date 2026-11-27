import AppKit

@MainActor enum NoteArchiveMenu {
    static func present(store: NoteStore) {
        let menu = NSMenu()
        let notes = store.notes.filter { $0.clearedAt != nil }
            .sorted { ($0.clearedAt ?? .distantPast) > ($1.clearedAt ?? .distantPast) }
        if notes.isEmpty {
            let empty = NSMenuItem(title: "No archived notes", action: nil, keyEquivalent: "")
            empty.isEnabled = false; menu.addItem(empty)
        } else {
            for note in notes {
                let line = note.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Empty note"
                let label = line.count > 54 ? String(line.prefix(54)) + "…" : line
                menu.addItem(NoteMenuAction.item("Restore — " + label) { store.restore(note.id) })
            }
        }
        _ = menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

@MainActor final class NoteMenuAction: NSObject {
    private let action: () -> Void
    private init(_ action: @escaping () -> Void) { self.action = action }
    @objc private func perform(_ sender: Any?) { action() }
    static func item(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let handler = NoteMenuAction(action)
        let item = NSMenuItem(title: title, action: #selector(perform(_:)), keyEquivalent: "")
        item.target = handler; item.representedObject = handler
        return item
    }
}
