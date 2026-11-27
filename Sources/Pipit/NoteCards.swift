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
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .frame(height: 276)
            .mask(alignment: .top) {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 0.84),
                                       .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .padding(.horizontal, -10)
            .accessibilityLabel("Saved notes")
        }
        .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 18)
        .frame(width: NotePanelLayout.width, height: NotePanelLayout.height, alignment: .top)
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
            ZStack(alignment: .topLeading) {
                if note.text.isEmpty {
                    Text("Write a note…").foregroundStyle(.secondary.opacity(0.8))
                        .padding(.leading, 5).padding(.top, 1).allowsHitTesting(false)
                }
                TextEditor(text: Binding(get: {
                    store.notes.first { $0.id == note.id }?.text ?? ""
                }, set: { store.update(note.id, text: $0) }))
                    .scrollContentBackground(.hidden)
                    .focused($focused, equals: note.id)
                    .accessibilityLabel("Write a note")
            }
            .font(.system(size: 17))
            .padding(.horizontal, 13).padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: 184)
        .overlay(alignment: .topLeading) {
            ClearNoteButton { store.clear(note.id); store.newDraft() }.padding(8)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: showRestoreMenu) { NoteControlGlyph(symbol: "clock.arrow.circlepath") }
                .buttonStyle(.plain)
                .help("Restore a recently cleared note").accessibilityLabel("Restore a recently cleared note")
                .modifier(HoverControlVisibility()).padding(8)
        }
        .overlay(alignment: .bottomTrailing) {
            CopyNoteButton(text: note.text) { store.copy(note.id) }.padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            if let error = store.error {
                Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
                    .padding(12).padding(.trailing, 42).help(error)
            } else if note.pinned {
                Button { store.pin(note.id) } label: { NoteControlGlyph(symbol: "pin.fill") }
                    .buttonStyle(.plain).help("Unpin note").accessibilityLabel("Unpin note")
                    .modifier(HoverControlVisibility()).padding(8)
            }
        }
        .modifier(CardHover())
        .padding(.horizontal, 10)
        .contextMenu {
            Button("New Note", systemImage: "square.and.pencil") { store.newDraft() }
            Button("Add Clipboard", systemImage: "doc.on.clipboard") {
                if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty { store.newDraft(text) }
            }
            Menu("Recently Cleared", systemImage: "clock.arrow.circlepath") { restoreItems }
            Divider()
            Button(note.pinned ? "Unpin" : "Keep", systemImage: note.pinned ? "pin.slash" : "pin") { store.pin(note.id) }
            Button("Copy & Clear", systemImage: "doc.on.doc") { store.copy(note.id, clear: true); store.newDraft() }
                .disabled(note.text.isEmpty)
        }
        .accessibilityAction(named: Text("Copy note")) { store.copy(note.id) }
        .accessibilityAction(named: Text("Clear note")) { store.clear(note.id); store.newDraft() }
    }
    private func showRestoreMenu() {
        let menu = NSMenu()
        let actions = RestoreMenuActions { store.restore($0) }
        if cleared.isEmpty {
            let empty = NSMenuItem(title: "No recently cleared notes", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for note in cleared {
                let item = NSMenuItem(title: preview(note.text), action: #selector(RestoreMenuActions.restore(_:)), keyEquivalent: "")
                item.target = actions; item.representedObject = note.id
                menu.addItem(item)
            }
        }
        _ = withExtendedLifetime(actions) {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
    @ViewBuilder private var restoreItems: some View {
        if cleared.isEmpty { Text("No recently cleared notes") }
        else {
            ForEach(cleared) { old in
                Button(preview(old.text)) { store.restore(old.id) }
            }
        }
    }
    private func preview(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Empty note"
        return line.count > 54 ? String(line.prefix(54)) + "…" : line
    }
}

@MainActor private final class RestoreMenuActions: NSObject {
    private let action: (UUID) -> Void
    init(action: @escaping (UUID) -> Void) { self.action = action }
    @objc func restore(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { action(id) }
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
            Text(note.text)
                .font(.system(size: 16)).foregroundStyle(.primary)
                .lineLimit(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 15).padding(.vertical, 12)
                .contentShape(RoundedRectangle(cornerRadius: 26))
                .onTapGesture(perform: edit)
        }
        .frame(height: 104)
        .overlay(alignment: .topLeading) { ClearNoteButton(action: clear).padding(8) }
        .overlay(alignment: .bottomTrailing) { CopyNoteButton(text: note.text, copy: copy).padding(8) }
        .overlay(alignment: .bottomLeading) {
            if note.pinned {
                Button(action: pin) { NoteControlGlyph(symbol: "pin.fill") }
                    .buttonStyle(.plain).help("Unpin note").accessibilityLabel("Unpin note")
                    .modifier(HoverControlVisibility()).padding(8)
            }
        }
        .modifier(CardHover())
        .contextMenu {
            Button("Edit", systemImage: "square.and.pencil", action: edit)
            Button(note.pinned ? "Unpin" : "Keep", systemImage: note.pinned ? "pin.slash" : "pin", action: pin)
            Button("Copy & Clear", systemImage: "doc.on.doc", action: copyAndClear)
            Button("Clear", systemImage: "xmark", action: clear)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Edit note"), edit)
        .accessibilityAction(named: Text("Copy note"), copy)
        .accessibilityAction(named: Text("Clear note"), clear)
        .help(note.pinned ? "Kept · Click to edit" : "Clears after 7 days without editing or copying · Click to edit")
    }
}

private struct NoteCardSurface<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content
    private var dark: Bool { scheme == .dark }
    var body: some View {
        content
            .background {
                ZStack {
                    if !reduceTransparency { CardBackdrop() }
                    LinearGradient(colors: dark ? [
                        Color(red: 0.07, green: 0.18, blue: 0.32),
                        Color(red: 0.18, green: 0.12, blue: 0.32)
                    ] : [
                        Color(red: 0.90, green: 0.96, blue: 1),
                        Color(red: 0.96, green: 0.92, blue: 1)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(reduceTransparency ? 1 : (dark ? 0.44 : 0.40))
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

private struct NoteControlsVisibilityKey: EnvironmentKey { static let defaultValue = false }
private struct NoteControlsOverrideKey: EnvironmentKey { static let defaultValue: Bool? = nil }
extension EnvironmentValues {
    // Deterministic offscreen previews; normal windows always use their own hover state.
    var noteControlsVisibilityOverride: Bool? {
        get { self[NoteControlsOverrideKey.self] }
        set { self[NoteControlsOverrideKey.self] = newValue }
    }
    var noteControlsVisible: Bool {
        get { self[NoteControlsVisibilityKey.self] }
        set { self[NoteControlsVisibilityKey.self] = newValue }
    }
}
private struct CardHover: ViewModifier {
    @State private var hovered = false
    @Environment(\.noteControlsVisibilityOverride) private var visibilityOverride
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 12) {
                    content.environment(\.noteControlsVisible, visibilityOverride ?? hovered)
                }
            } else { content.environment(\.noteControlsVisible, visibilityOverride ?? hovered) }
        }
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
    }
}
private struct HoverControlVisibility: ViewModifier {
    @Environment(\.noteControlsVisible) private var visible
    @ViewBuilder func body(content: Content) -> some View {
        if visible { content.transition(.opacity) }
    }
}
private struct NoteControlGlyph: View {
    let symbol: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var glyph: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary).frame(width: 36, height: 36).contentShape(Circle())
            .background {
                Circle()
                    .fill(scheme == .dark ? Color(red: 0.17, green: 0.23, blue: 0.34) : Color(red: 0.96, green: 0.98, blue: 1))
                    .overlay {
                        Circle().fill(LinearGradient(colors: [.white.opacity(0.20), .clear],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .overlay {
                        Circle().strokeBorder(LinearGradient(colors: [
                            .white.opacity(scheme == .dark ? 0.44 : 1),
                            .white.opacity(0.12),
                            .black.opacity(0.14)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.22), radius: 8, x: 0, y: 4)
            }
    }
    var body: some View {
        Group {
            if #available(macOS 26.0, *), !reduceTransparency {
                glyph.glassEffect(.regular.interactive(), in: .circle)
            } else {
                glyph.overlay { Circle().strokeBorder(.primary.opacity(0.10), lineWidth: 0.75) }
            }
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.30 : 0.15), radius: 6, x: 0, y: 3)
    }
}
private struct ClearNoteButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { NoteControlGlyph(symbol: "xmark") }
            .buttonStyle(.plain).modifier(HoverControlVisibility())
            .help("Clear note · recoverable for 7 days").accessibilityLabel("Clear note")
    }
}
private struct CopyNoteButton: View {
    let text: String
    let copy: () -> Void
    @State private var copied = false
    var body: some View {
        Button { copy(); copied = true } label: {
            NoteControlGlyph(symbol: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.plain).disabled(text.isEmpty).modifier(HoverControlVisibility())
        .help(copied ? "Copied" : "Copy note").accessibilityLabel(copied ? "Copied" : "Copy note")
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            copied = false
        }
    }
}
