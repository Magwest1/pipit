import AppKit
import SwiftUI
import PipitCore

struct NotesView: View {
    @ObservedObject var store: NoteStore
    let dismiss: () -> Void
    @FocusState private var focused: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var history: [Note] { store.notes.filter { $0.clearedAt == nil && $0.id != store.composerID } }
    private var cleared: [Note] {
        store.notes.filter { $0.clearedAt != nil }.sorted { ($0.clearedAt ?? .distantPast) > ($1.clearedAt ?? .distantPast) }
    }
    var body: some View {
        VStack(spacing: 12) {
            if let id = store.composerID, let note = store.notes.first(where: { $0.id == id }) {
                composer(note)
            }
            ScrollView(.vertical) {
                LazyVStack(spacing: 10) {
                    ForEach(history) { note in
                        NoteHistoryCard(note: note, copy: { store.copy(note.id) },
                                        clear: { store.clear(note.id) }, pin: { store.pin(note.id) },
                                        edit: { store.edit(note.id) }, copyAndClear: { store.copy(note.id, clear: true) })
                    }
                }
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .frame(height: 276)
            .mask(alignment: .top) {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 0.84),
                                       .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityLabel("Saved notes")
        }
        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 18)
        .frame(width: 404, height: 504, alignment: .top)
        .onExitCommand(perform: dismiss)
        .onAppear { focused = store.composerID }
        .onChange(of: store.composerID) { _, id in focused = id }
        .onChange(of: focused) { _, id in store.editing = id }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if (notification.object as? NSWindow)?.title == "Pipit Notes" { focused = store.composerID }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: history.map(\.id))
    }

    private func composer(_ note: Note) -> some View {
        NoteCardSurface {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Spacer()
                    Menu {
                        if cleared.isEmpty { Text("No recently cleared notes") }
                        else {
                            ForEach(cleared) { old in
                                Button(preview(old.text)) { store.restore(old.id) }
                            }
                        }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath").frame(width: 24, height: 24)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .foregroundStyle(.secondary)
                    .help("Restore a recently cleared note")
                    .accessibilityLabel("Restore a recently cleared note")
                }
                .frame(height: 22)
                ZStack(alignment: .topLeading) {
                    if note.text.isEmpty {
                        Text("Write a note…").foregroundStyle(.tertiary)
                            .padding(.leading, 5).padding(.top, 1).allowsHitTesting(false)
                    }
                    TextEditor(text: Binding(get: {
                        store.notes.first { $0.id == note.id }?.text ?? ""
                    }, set: { store.update(note.id, text: $0) }))
                        .scrollContentBackground(.hidden)
                        .focused($focused, equals: note.id)
                        .accessibilityLabel("Write a note")
                }
                .font(.system(size: 15))
                .frame(maxHeight: .infinity)
                HStack {
                    if let error = store.error {
                        Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
                            .textSelection(.enabled).help(error)
                    } else if note.pinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    CopyNoteButton(text: note.text) { store.copy(note.id) }
                }
                .frame(height: 22)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(height: 184)
        .padding(.horizontal, 10)
        .overlay(alignment: .topLeading) {
            ClearNoteButton { store.clear(note.id); store.newDraft() }.padding(.leading, 5).offset(y: -5)
        }
        .contextMenu {
            Button("New Note", systemImage: "square.and.pencil") { store.newDraft() }
            Button("Add Clipboard", systemImage: "doc.on.clipboard") {
                if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty { store.newDraft(text) }
            }
            Divider()
            Button(note.pinned ? "Unpin" : "Keep", systemImage: note.pinned ? "pin.slash" : "pin") { store.pin(note.id) }
            Button("Copy & Clear", systemImage: "doc.on.doc") { store.copy(note.id, clear: true); store.newDraft() }
                .disabled(note.text.isEmpty)
        }
        .modifier(HoverClearVisibility())
        .accessibilityAction(named: Text("Clear note")) { store.clear(note.id); store.newDraft() }
    }
    private func preview(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Empty note"
        return line.count > 54 ? String(line.prefix(54)) + "…" : line
    }
}

private struct NoteHistoryCard: View {
    let note: Note
    let copy: () -> Void
    let clear: () -> Void
    let pin: () -> Void
    let edit: () -> Void
    let copyAndClear: () -> Void
    var body: some View {
        NoteCardSurface {
            VStack(alignment: .leading, spacing: 4) {
                Text(note.text)
                    .font(.system(size: 14)).foregroundStyle(.primary)
                    .lineLimit(3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 3)
                    .contentShape(Rectangle()).onTapGesture(perform: edit)
                HStack {
                    if note.pinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    CopyNoteButton(text: note.text, copy: copy)
                }
                .frame(height: 20)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .contentShape(RoundedRectangle(cornerRadius: 26))
        }
        .frame(height: 104)
        .overlay(alignment: .topLeading) { ClearNoteButton(action: clear).offset(x: -5, y: -5) }
        .modifier(HoverClearVisibility())
        .contextMenu {
            Button("Edit", systemImage: "square.and.pencil", action: edit)
            Button(note.pinned ? "Unpin" : "Keep", systemImage: note.pinned ? "pin.slash" : "pin", action: pin)
            Button("Copy & Clear", systemImage: "doc.on.doc", action: copyAndClear)
            Button("Clear", systemImage: "xmark", action: clear)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Edit note"), edit)
        .accessibilityAction(named: Text("Clear note"), clear)
        .help(note.pinned ? "Kept · Click to edit" : "Clears after 7 days without editing or copying · Click to edit")
    }
}

private struct NoteCardSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content
    var body: some View {
        content
            .background {
                ZStack {
                    if !reduceTransparency { CardBackdrop() }
                    if scheme == .dark {
                        Color(white: 0.12).opacity(reduceTransparency ? 1 : 0.78)
                    } else {
                        Color(white: 0.98).opacity(reduceTransparency ? 1 : 0.80)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(scheme == .dark ? .white.opacity(0.13) : .black.opacity(0.10), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.26 : 0.12), radius: 10, x: 0, y: 5)
    }
}

private struct CardBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct ClearVisibilityKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var showsClearButton: Bool {
        get { self[ClearVisibilityKey.self] }
        set { self[ClearVisibilityKey.self] = newValue }
    }
}
private struct HoverClearVisibility: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content.environment(\.showsClearButton, hovered).onHover { hovered = $0 }
    }
}
private struct ClearNoteButton: View {
    let action: () -> Void
    @Environment(\.showsClearButton) private var visible
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                .frame(width: 22, height: 22).background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .opacity(visible ? 1 : 0).allowsHitTesting(visible)
        .help("Clear note · recoverable for 7 days").accessibilityLabel("Clear note")
        .accessibilityHidden(!visible)
    }
}
private struct CopyNoteButton: View {
    let text: String
    let copy: () -> Void
    @State private var copied = false
    var body: some View {
        Button {
            copy(); copied = true
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12)).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).disabled(text.isEmpty)
        .help(copied ? "Copied" : "Copy note").accessibilityLabel(copied ? "Copied" : "Copy note")
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            copied = false
        }
    }
}
