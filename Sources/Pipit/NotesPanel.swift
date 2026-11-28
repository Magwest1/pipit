import AppKit
import SwiftUI

enum NotePanelLayout {
    static let width: CGFloat = 500
    static let height: CGFloat = 504
}

final class ScratchPanel: NSPanel {
    var onNewNote: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "n", let onNewNote {
            onNewNote(); return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class NotesPanel: NSObject, NSWindowDelegate {
    let panel: ScratchPanel
    let store: NoteStore
    private var outside: Any?
    init(store: NoteStore) {
        self.store = store
        panel = ScratchPanel(contentRect: NSRect(x: 0, y: 0, width: NotePanelLayout.width, height: NotePanelLayout.height),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "Pipit Notes"
        panel.isOpaque = false
        // Keep the window hittable between the visually separate cards.
        panel.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.01)
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: NotesView(store: store, dismiss: { [weak self] in self?.hide() }))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.onNewNote = { [weak store] in store?.newDraft() }
        panel.delegate = self
    }
    func toggle() { panel.isVisible ? hide() : show() }
    func show() {
        store.beginSession()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: max(frame.minX, frame.maxX - panel.frame.width - 8),
                                        y: max(frame.minY, frame.maxY - panel.frame.height - 8)))
        }
        panel.makeKeyAndOrderFront(nil)
        if outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.hide() }
            }
        }
    }
    func showArchive() {
        show()
        NoteArchiveMenu.present(store: store)
    }
    func hide() {
        NoteSwipeScrollCapture.shared.cancel(window: panel)
        panel.orderOut(nil)
        NotificationCenter.default.post(name: .pipitNotesHidden, object: panel)
        store.dismiss()
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
    func windowDidResignKey(_ notification: Notification) { if panel.isVisible { hide() } }
}
