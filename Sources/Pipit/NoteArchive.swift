import AppKit
import SwiftUI
import PipitCore

struct ArchiveNotesView: View {
    @ObservedObject var store: NoteStore
    let close: () -> Void
    private var notes: [Note] {
        store.notes.filter { $0.clearedAt != nil }
            .sorted { ($0.clearedAt ?? .distantPast) > ($1.clearedAt ?? .distantPast) }
    }
    var body: some View {
        VStack(spacing: 10) {
            NoteCardSurface {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Archive").font(.system(size: 19, weight: .semibold))
                        Text(store.flushAfter == .never ? "Kept until restored" : "Deletes after \(store.flushAfter.rawValue)").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Close", action: close).buttonStyle(.plain)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.vertical, 10).contentShape(Rectangle())
                }.padding(18)
            }.padding(.horizontal, 20)
            ScrollView(.vertical) {
                LazyVStack(spacing: 10) {
                    if notes.isEmpty {
                        NoteCardSurface {
                            Text("No archived notes").font(.system(size: 15)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 32)
                        }
                    }
                    ForEach(notes) { note in
                        NoteCardSurface {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(note.text).font(.system(size: 16)).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack {
                                    Text(expiry(note)).font(.system(size: 11)).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Restore") { store.restore(note.id) }
                                        .buttonStyle(.plain).font(.system(size: 13, weight: .medium))
                                        .padding(.vertical, 4).contentShape(Rectangle())
                                }
                            }.padding(18)
                        }
                    }
                }.padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 28)
                    .contentShape(Rectangle())
            }.scrollIndicators(.hidden)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.01))
        }.padding(.top, 14).padding(.bottom, 18)
            .onExitCommand(perform: close)
    }
    private func expiry(_ note: Note) -> String {
        guard let interval = store.flushAfter.interval else { return "Never auto-deletes" }
        let seconds = (note.clearedAt ?? Date()).addingTimeInterval(interval).timeIntervalSinceNow
        if seconds < 3600 { return "Deletes within an hour" }
        if seconds < 86400 { return "Deletes in \(Int(ceil(seconds / 3600))) hours" }
        return "Deletes in \(Int(ceil(seconds / 86400))) days"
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
