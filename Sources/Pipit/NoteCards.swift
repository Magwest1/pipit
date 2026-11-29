import AppKit
import SwiftUI
import PipitCore

struct NotesView: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var presentation: NotePanelPresentation
    let dismiss: () -> Void
    @State private var requestedFocus: NoteFocusRequest?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var history: [Note] { store.notes.filter { $0.clearedAt == nil && $0.id != store.composerID } }
    var body: some View {
        HStack(spacing: 0) {
            notesColumn.environment(\.noteColumnWidth, presentation.columns.notes)
            if presentation.columns.showsArchive {
                ArchiveNotesView(store: store, close: { presentation.requestArchive(false) })
                    .frame(width: presentation.columns.archive, height: NotePanelLayout.height)
            }
        }
        .frame(width: presentation.columns.total, height: NotePanelLayout.height, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func exit() {
        if presentation.columns.showsArchive { presentation.requestArchive(false) }
        else { dismiss() }
    }
    private var notesColumn: some View {
        VStack(spacing: 0) {
            if let id = store.composerID, let note = store.notes.first(where: { $0.id == id && $0.clearedAt == nil }) {
                card(note, draft: true).id(note.id)
            }
            ScrollView(.vertical) {
                LazyVStack(spacing: 10) {
                    ForEach(history) { note in card(note, draft: false) }
                }
                .padding(.top, 20).padding(.bottom, 40)
                .contentShape(Rectangle())
            }
            .scrollIndicators(.hidden).frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 0.85),
                                       .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.01))
        }
        .padding(.top, 14).padding(.bottom, 18)
        .frame(width: presentation.columns.notes, height: NotePanelLayout.height, alignment: .top)
        .onExitCommand(perform: exit)
        .onAppear { requestFocus(store.composerID) }
        .onChange(of: presentation.composerFocusRequest) { _, _ in requestFocus(store.composerID) }
        .onChange(of: store.composerID) { _, id in requestFocus(id) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if (notification.object as? NSWindow)?.title == "Pipit Notes" { requestFocus(store.composerID) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: history.map(\.id))
    }
    private func card(_ note: Note, draft: Bool) -> some View {
        ExpandableNoteCard(note: note, draft: draft,
                      copy: { store.copy(note.id) }, archive: { store.clear(note.id) },
                      openArchive: { presentation.requestArchive(true) }, dismiss: dismiss,
                      menu: { contextMenu(note, draft: draft) },
                      editor: { scroll in editor(note, draft: draft, scroll: scroll) }) {
            ZStack(alignment: .bottomLeading) {
                if draft, let error = store.error {
                    Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2).padding(12).help(error)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityAction(named: Text("Copy note")) { store.copy(note.id) }
        .accessibilityAction(named: Text("Open archive")) { presentation.requestArchive(true) }
        .accessibilityAction(named: Text(draft ? "Hide notes" : "Move note to archive")) {
            if draft { dismiss() } else { store.clear(note.id) }
        }
        .accessibilityAction(named: Text(note.pinned ? "Unpin note" : "Keep note")) { store.pin(note.id) }
        .help(draft ? "⌘Enter saves · Swipe left for Copy and Archive · Swipe right to hide" : "Swipe right to archive · Swipe left for Copy and Archive")
    }
    private func contextMenu(_ note: Note, draft: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(NoteMenuAction.item("Copy note") { store.copy(note.id) })
        if draft {
            menu.addItem(NoteMenuAction.item("Save note — ⌘Enter") {
                if store.submit(note.id) { requestFocus(store.composerID) }
            })
            menu.addItem(NoteMenuAction.item("Hide notes") { dismiss() })
        } else {
            menu.addItem(NoteMenuAction.item(note.pinned ? "Unpin" : "Keep") { store.pin(note.id) })
            menu.addItem(NoteMenuAction.item("Move to archive") { store.clear(note.id) })
        }
        menu.addItem(NoteMenuAction.item("Open archive") { presentation.requestArchive(true) })
        return menu
    }
    private func requestFocus(_ id: UUID?) {
        requestedFocus = id.map { NoteFocusRequest(noteID: $0) }
    }
    private func editor(_ note: Note, draft: Bool, scroll: @escaping (NSEvent) -> Void) -> NoteTextEditor {
        NoteTextEditor(text: Binding(get: {
            store.notes.first { $0.id == note.id }?.text ?? ""
        }, set: { store.update(note.id, text: $0) }), noteID: note.id, fontSize: draft ? 17 : 16,
                       placeholder: draft ? "Write a note…" : "",
                       focusRequest: requestedFocus?.noteID == note.id ? requestedFocus?.token : nil,
                       scrollsStack: !draft, onHorizontalScroll: scroll,
                       onBeginEditing: {
                           store.edit(note.id)
                           if requestedFocus?.noteID != note.id { requestFocus(note.id) }
                       }, onEndEditing: {
                           if store.editing == note.id { store.editing = nil }
                       }, onSubmit: {
                           if store.submit(note.id) { requestFocus(store.composerID) }
                       }, onDismiss: exit, onCopy: { store.touch(note.id) })
    }
}

/// Shares the overflow treatment between the composer and compact history cards.
private struct ExpandableNoteCard<Overlay: View>: View {
    let note: Note
    let draft: Bool
    let copy: () -> Void
    let archive: () -> Void
    let openArchive: () -> Void
    let dismiss: () -> Void
    let menu: () -> NSMenu
    let editor: (@escaping (NSEvent) -> Void) -> NoteTextEditor
    @ViewBuilder let overlay: Overlay
    @Environment(\.noteColumnWidth) private var columnWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    private var collapsedHeight: CGFloat { draft ? 184 : 104 }
    private var textHeight: CGFloat {
        NoteTextEditor.contentHeight(note.text, fontSize: draft ? 17 : 16, width: columnWidth - 76)
    }
    private var overflows: Bool { textHeight > collapsedHeight - 24 }
    private var showsFooter: Bool { overflows || expanded }
    private var height: CGFloat {
        expanded ? min(draft ? 360 : .greatestFiniteMagnitude,
                       max(collapsedHeight, textHeight + 24 + 32)) : collapsedHeight
    }

    var body: some View {
        SwipeNoteCard(draft: draft, height: height, copy: copy, archive: archive,
                      openArchive: openArchive, dismiss: dismiss, menu: menu) { scroll in
            ZStack(alignment: .bottom) {
                noteEditor(scroll)
                    .padding(.horizontal, 18).padding(.top, 12)
                    .padding(.bottom, expanded ? 44 : 12)
                    .mask(alignment: .bottom) {
                        if showsFooter && !expanded {
                            VStack(spacing: 0) {
                                Rectangle()
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 42)
                            }
                        } else { Rectangle() }
                    }
                if showsFooter {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Text(expanded ? "Show less" : "Read more")
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .padding(.top, expanded ? 0 : 16)
                        .background {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: Color(red: 0.08, green: 0.12, blue: 0.16).opacity(0.92), location: expanded ? 0 : 0.4),
                                .init(color: Color(red: 0.08, green: 0.12, blue: 0.16), location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Show less of note" : "Read full note")
                }
                overlay
            }
        }
    }

    private func noteEditor(_ scroll: @escaping (NSEvent) -> Void) -> NoteTextEditor {
        var view = editor(scroll)
        // The expanded composer scrolls internally; saved notes grow inside the history list.
        view.scrollsStack = !draft
        return view
    }
}

private struct NoteFocusRequest {
    let noteID: UUID
    let token = UUID()
}

struct NoteCardSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content
    private var dark: Bool { scheme == .dark }
    var body: some View {
        content
            .background {
                ZStack {
                    if !reduceTransparency { CardBackdrop() }
                    (dark ? Color(red: 0.11, green: 0.16, blue: 0.20) : Color(red: 0.94, green: 0.97, blue: 0.985))
                        .opacity(reduceTransparency ? 1 : 0.42)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [
                        .white.opacity(dark ? 0.28 : 0.95),
                        .white.opacity(dark ? 0.06 : 0.28),
                        .black.opacity(dark ? 0.22 : 0.12)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(dark ? 0.32 : 0.16), radius: 18, x: 0, y: 9)
            .shadow(color: .black.opacity(dark ? 0.20 : 0.08), radius: 3, x: 0, y: 2)
    }
}

private struct CardBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.alphaValue = 0.52
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
