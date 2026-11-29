import AppKit
import XCTest
import PipitCore
@testable import Pipit

final class SettingsTests: XCTestCase {
    @MainActor func testRetentionPreferencesPersistAndApplyIndependently() async throws {
        let suite = "PipitTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let file = directory.appendingPathComponent("notes.json")
        let store = NoteStore(fileURL: file, defaults: defaults)
        XCTAssertEqual(store.archiveAfter, .week)
        XCTAssertEqual(store.flushAfter, .week)
        store.flushAfter = .never
        let old = Note(text: "Inactive", now: Date().addingTimeInterval(-7200))
        var archived = Note(text: "Archived")
        archived.clearedAt = Date().addingTimeInterval(-400 * 86400)
        store.notes = [old, archived]
        store.archiveAfter = .hour
        XCTAssertNotNil(store.notes.first { $0.id == old.id }?.clearedAt)
        XCTAssertNotNil(store.notes.first { $0.id == archived.id })
        store.flushAfter = .hour
        XCTAssertNil(store.notes.first { $0.id == archived.id })
        let reopened = NoteStore(fileURL: file, defaults: defaults)
        XCTAssertEqual(reopened.archiveAfter, .hour)
        XCTAssertEqual(reopened.flushAfter, .hour)
    }

    @MainActor func testStorageMovePreservesArchiveDraftAndRestartLocation() async throws {
        let suite = "PipitTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let source = root.appendingPathComponent("source")
        let destination = root.appendingPathComponent("destination")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let store = NoteStore(fileURL: source.appendingPathComponent("notes.json"), defaults: defaults)
        let archived = store.add("Archived thought")
        store.clear(archived)
        store.beginSession()
        let draft = try XCTUnwrap(store.composerID)
        store.update(draft, text: "Unfinished")
        let original = store.notes
        // A folder URL with a trailing slash must still be treated as the same location.
        try store.moveStorage(to: URL(fileURLWithPath: source.path, isDirectory: true))
        XCTAssertNil(defaults.string(forKey: "notesDirectory"))
        try store.moveStorage(to: destination)
        XCTAssertEqual(store.notes, original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("notes.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("draft.json").path))
        let reopened = NoteStore(defaults: defaults)
        XCTAssertEqual(reopened.storageDirectory.resolvingSymlinksInPath().path, destination.resolvingSymlinksInPath().path)
        XCTAssertEqual(reopened.notes, original)
        XCTAssertEqual(reopened.composerID, draft)
        reopened.update(draft, text: "Saved at new location")
        XCTAssertEqual(try NoteFile(url: destination.appendingPathComponent("notes.json")).load().first { $0.id == draft }?.text,
                       "Saved at new location")
    }

    @MainActor func testStorageMoveRefusesExistingFilesAndMissingDestination() async throws {
        let suite = "PipitTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let source = root.appendingPathComponent("source")
        let destination = root.appendingPathComponent("destination")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let store = NoteStore(fileURL: source.appendingPathComponent("notes.json"), defaults: defaults)
        store.add("Keep me")
        let existing = destination.appendingPathComponent("notes.json")
        let data = Data("Do not overwrite".utf8)
        try data.write(to: existing)
        XCTAssertThrowsError(try store.moveStorage(to: destination))
        XCTAssertEqual(try Data(contentsOf: existing), data)
        XCTAssertEqual(store.storageDirectory.path, source.path)
        XCTAssertNil(defaults.string(forKey: "notesDirectory"))
        XCTAssertThrowsError(try store.moveStorage(to: root.appendingPathComponent("missing/folder")))
        XCTAssertEqual(store.storageDirectory.path, source.path)
        XCTAssertEqual(try NoteFile(url: source.appendingPathComponent("notes.json")).load(), store.notes)
    }

    @MainActor func testCommandCommaFromNotesAndApplicationMenu() async throws {
        _ = NSApplication.shared
        let panel = ScratchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        var opened = false
        panel.onSettings = { opened = true }
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: ",",
            charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43))
        XCTAssertTrue(panel.performKeyEquivalent(with: event))
        XCTAssertTrue(opened)
        let previousMenu = NSApp.mainMenu
        defer { NSApp.mainMenu = previousMenu }
        let delegate = AppDelegate()
        delegate.installMainMenu()
        let item = try XCTUnwrap(NSApp.mainMenu?.items.first?.submenu?.items.first)
        XCTAssertEqual(item.title, "Settings…")
        XCTAssertEqual(item.keyEquivalent, ",")
        XCTAssertEqual(item.keyEquivalentModifierMask, .command)
    }
}
