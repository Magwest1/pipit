import AppKit
import SwiftUI
import PipitCore

final class ScratchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class NotesPanel: NSObject, NSWindowDelegate {
    let panel: ScratchPanel
    let store: NoteStore
    private var outside: Any?
    init(store: NoteStore) {
        self.store = store
        panel = ScratchPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 510),
                             styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
                             backing: .buffered, defer: false)
        super.init()
        panel.title = "Pipit"; panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true; panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false; panel.minSize = NSSize(width: 360, height: 300)
        panel.contentView = NSHostingView(rootView: NotesView(store: store, dismiss: { [weak self] in self?.hide() }))
        panel.delegate = self
    }
    func toggle() { panel.isVisible ? hide() : show() }
    func show() {
        store.sweep()
        if !store.notes.contains(where: { $0.clearedAt == nil }) { store.add() }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
        if outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.hide() }
            }
        }
    }
    func hide() {
        panel.orderOut(nil); store.dismiss()
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
    func windowDidResignKey(_ notification: Notification) { if panel.isVisible { hide() } }
}

struct NotesView: View {
    @ObservedObject var store: NoteStore
    let dismiss: () -> Void
    @State private var recovery = false
    @FocusState private var focused: UUID?
    private var visible: [Note] { store.notes.filter { recovery ? $0.clearedAt != nil : $0.clearedAt == nil } }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(recovery ? "Recently Cleared" : "A little room to think.").font(.headline)
                Spacer()
                Button { recovery.toggle() } label: { Image(systemName: recovery ? "arrow.left" : "clock.arrow.circlepath") }
                    .help(recovery ? "Back to notes" : "Recently Cleared")
            }
            if let error = store.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(visible) { note in
                        VStack(alignment: .leading, spacing: 8) {
                            if recovery {
                                Text(note.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                                Button("Restore") { store.restore(note.id) }
                            } else {
                                TextEditor(text: Binding(get: {
                                    store.notes.first { $0.id == note.id }?.text ?? ""
                                }, set: { store.update(note.id, text: $0) }))
                                    .font(.system(size: 14)).scrollContentBackground(.hidden)
                                    .frame(minHeight: 88).focused($focused, equals: note.id)
                                HStack(spacing: 10) {
                                    Button { store.pin(note.id) } label: { Image(systemName: note.pinned ? "pin.fill" : "pin") }
                                        .help(note.pinned ? "Unpin" : "Keep this note")
                                    Text(expiry(note)).font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Copy") { store.copy(note.id) }
                                    Menu {
                                        Button("Copy & Clear") { store.copy(note.id, clear: true) }
                                        Button("Clear") { store.clear(note.id) }
                                    } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                                }
                            }
                        }
                        .padding(12).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            if !recovery {
                HStack {
                    Button("New Note") { focused = store.add() }.keyboardShortcut("n")
                    Button("Add Clipboard") {
                        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty { focused = store.add(text) }
                    }
                    Spacer()
                    Text("Unpinned · 7 days idle").font(.caption2).foregroundStyle(.secondary)
                }
            } else { Text("Recover cleared notes for 7 days.").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(18).frame(minWidth: 360, minHeight: 280)
        .onExitCommand(perform: dismiss)
        .onChange(of: focused) { _, value in store.editing = value }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if !recovery { focused = store.editing ?? visible.first?.id }
        }
    }
    private func expiry(_ note: Note) -> String {
        if note.pinned { return "Kept" }
        let days = max(1, Int(ceil((note.lastUsed.addingTimeInterval(Retention.interval).timeIntervalSinceNow) / 86400)))
        return "Clears in \(days)d"
    }
}
