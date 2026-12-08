import AppKit
import SwiftUI
import PipitCore

struct SettingsView: View {
    @ObservedObject var store: NoteStore
    let hotkeys: Hotkeys
    let showError: (String) -> Void

    var body: some View {
        Form {
            Section("Notes") {
                Picker("Archive inactive notes after", selection: $store.archiveAfter) {
                    ForEach(RetentionDuration.allCases, id: \.self) { duration in
                        Text(duration.rawValue).tag(duration)
                    }
                }
                Picker("Delete archived notes after", selection: $store.flushAfter) {
                    ForEach(RetentionDuration.allCases, id: \.self) { duration in
                        Text(duration.rawValue).tag(duration)
                    }
                }
                Text("Editing or copying restarts the inactivity timer. Pinned notes stay. Archived notes are permanently deleted when their time is up. Changes apply immediately.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Storage") {
                LabeledContent("Notes folder") {
                    Text(store.storageDirectory.path).textSelection(.enabled)
                        .lineLimit(2).truncationMode(.middle)
                        .help(store.storageDirectory.path)
                }
                HStack {
                    Button("Choose Folder…", action: chooseFolder)
                    Button("Show in Finder") { NSWorkspace.shared.open(store.storageDirectory) }
                }
                Text("Changing folders moves your notes, archive, and unfinished draft. OCR models stay in Application Support.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Keyboard Shortcuts") {
                LabeledContent("Quick Notes") { ShortcutControl(hotkeys: hotkeys, id: 1, showError: showError) }
                LabeledContent("Capture Text") { ShortcutControl(hotkeys: hotkeys, id: 2, showError: showError) }
                LabeledContent("Black Out External Displays") { ShortcutControl(hotkeys: hotkeys, id: 3, showError: showError) }
                Text("Click a shortcut to change it. Escape cancels.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 560)
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.title = "Choose Notes Folder"
        picker.message = "Move your notes, archive, and unfinished draft to this folder."
        picker.prompt = "Move Notes Here"
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.allowsMultipleSelection = false
        picker.directoryURL = store.storageDirectory
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            try store.moveStorage(to: url)
            if let error = store.error { showError(error) }
        }
        catch { showError(error.localizedDescription) }
    }
}

private struct ShortcutControl: NSViewRepresentable {
    let hotkeys: Hotkeys
    let id: UInt32
    let showError: (String) -> Void

    func makeNSView(context: Context) -> ShortcutButton {
        let button = ShortcutButton(title: hotkeys.binding(id).label, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.onRecord = { [weak button] value in
            do { try hotkeys.set(value, id: id); button?.title = value.label }
            catch { showError(error.localizedDescription) }
        }
        return button
    }

    func updateNSView(_ button: ShortcutButton, context: Context) {}
}
