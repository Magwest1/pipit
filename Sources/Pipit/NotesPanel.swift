import AppKit
import SwiftUI

enum NotePanelLayout {
    static let width: CGFloat = 500
    static let initialHeight: CGFloat = 504
    static let archiveWidth: CGFloat = 320
}


struct NotePanelColumns {
    var notes: CGFloat = NotePanelLayout.width
    var archive: CGFloat = NotePanelLayout.archiveWidth
    var showsArchive = false
    var total: CGFloat { notes + (showsArchive ? archive : 0) }
}

@MainActor final class NotePanelPresentation: ObservableObject {
    @Published private(set) var columns = NotePanelColumns()
    @Published private(set) var composerFocusRequest = UUID()
    func focusComposer() { composerFocusRequest = UUID() }
    var onArchiveChange: ((Bool) -> Void)?
    func requestArchive(_ show: Bool) {
        if let onArchiveChange { onArchiveChange(show) }
        else { apply(show, availableWidth: 820) }
    }
    func apply(_ show: Bool, availableWidth: CGFloat) {
        let scale = min(1, availableWidth / (show ? 820 : 500))
        columns = NotePanelColumns(notes: 500 * scale, archive: 320 * scale, showsArchive: show)
    }
}

final class ScratchPanel: NSPanel {
    var onNewNote: (() -> Void)?
    var onSettings: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers == ",", let onSettings {
            onSettings(); return true
        }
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
    let presentation = NotePanelPresentation()
    private var outside: Any?
    init(store: NoteStore) {
        self.store = store
        panel = ScratchPanel(contentRect: NSRect(x: 0, y: 0, width: NotePanelLayout.width, height: NotePanelLayout.initialHeight),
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
        let hosting = NSHostingView(rootView: NotesView(store: store, presentation: presentation, dismiss: { [weak self] in self?.hide() }))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.onNewNote = { [weak self] in
            self?.store.newDraft()
            self?.presentation.focusComposer()
        }
        panel.delegate = self
        presentation.onArchiveChange = { [weak self] show in self?.setArchiveVisible(show) }
    }
    func toggle() { panel.isVisible ? hide() : show() }
    func show() {
        store.beginSession()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            presentation.apply(presentation.columns.showsArchive, availableWidth: max(1, frame.width - 16))
            panel.setFrame(NSRect(x: max(frame.minX, frame.maxX - presentation.columns.total - 8),
                                  y: frame.minY, width: presentation.columns.total, height: frame.height),
                           display: true)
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
        setArchiveVisible(true)
    }
    func setArchiveVisible(_ show: Bool) {
        NoteSwipeScrollCapture.shared.cancel(window: panel)
        if show { store.sweep() }
        let visible = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let right = min(panel.frame.maxX, (visible.map { $0.maxX - 8 } ?? panel.frame.maxX))
        let top = panel.frame.maxY
        presentation.apply(show, availableWidth: max(1, (visible?.width ?? 836) - 16))
        let target = NSRect(x: right - presentation.columns.total, y: top - panel.frame.height,
                            width: presentation.columns.total, height: panel.frame.height)
        panel.setFrame(target, display: true,
                       animate: panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    func hide() {
        NoteSwipeScrollCapture.shared.cancel(window: panel)
        panel.orderOut(nil)
        setArchiveVisible(false)
        NotificationCenter.default.post(name: .pipitNotesHidden, object: panel)
        store.dismiss()
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }
    func windowDidResignKey(_ notification: Notification) { if panel.isVisible { hide() } }
}
