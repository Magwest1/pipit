import AppKit
import XCTest
import PipitCore
@testable import Pipit

final class ReviewRegressionTests: XCTestCase {
    @MainActor private func withStore(_ body: (NoteStore, URL, UserDefaults) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "PipitTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"), defaults: defaults)
        try body(store, root, defaults)
    }

    @MainActor func testInactiveDraftSurvivesDismissalRestartAndEditingAnotherNote() async throws {
        try withStore { store, root, defaults in
            store.beginSession()
            let draft = try XCTUnwrap(store.composerID)
            store.update(draft, text: "Unfinished")
            let old = Date().addingTimeInterval(-400 * 86400)
            let index = try XCTUnwrap(store.notes.firstIndex { $0.id == draft })
            store.notes[index].lastUsed = old
            store.dismiss()
            XCTAssertNil(store.notes[index].clearedAt)
            let reopened = NoteStore(fileURL: root.appendingPathComponent("notes.json"), defaults: defaults)
            let saved = reopened.add("Saved card")
            reopened.edit(saved)
            reopened.archiveAfter = .hour
            XCTAssertNil(reopened.notes.first { $0.id == draft }?.clearedAt)
            reopened.beginSession()
            XCTAssertEqual(reopened.composerID, draft)
        }
    }

    @MainActor func testExternalChangesArePreservedAndSubmitKeepsDraftOnFailure() async throws {
        try withStore { store, root, _ in
            store.beginSession()
            let draft = try XCTUnwrap(store.composerID)
            store.update(draft, text: "My edit")
            let file = NoteFile(url: root.appendingPathComponent("notes.json"))
            let external = [Note(text: "Written by another process")]
            try file.save(external)
            XCTAssertFalse(store.submit(draft))
            XCTAssertEqual(store.composerID, draft)
            XCTAssertEqual(store.editing, draft)
            XCTAssertEqual(store.notes.count, 1)
            XCTAssertEqual(try file.load(), external)
            XCTAssertNotNil(store.error)
        }
    }

    @MainActor func testDeletedFilesAreNotRecreatedOverExternalChanges() async throws {
        try withStore { store, root, _ in
            store.beginSession()
            let file = root.appendingPathComponent("notes.json")
            try FileManager.default.removeItem(at: file)
            store.save()
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            XCTAssertNotNil(store.error)
        }
    }

    @MainActor func testCorruptDraftMetadataIsReportedAndPreserved() async throws {
        try withStore { store, root, defaults in
            store.beginSession()
            let draft = root.appendingPathComponent("draft.json")
            let corrupt = Data("broken".utf8)
            try corrupt.write(to: draft)
            let before = try Data(contentsOf: root.appendingPathComponent("notes.json"))
            let reopened = NoteStore(fileURL: root.appendingPathComponent("notes.json"), defaults: defaults)
            XCTAssertNotNil(reopened.error)
            reopened.beginSession()
            reopened.save()
            XCTAssertEqual(try Data(contentsOf: draft), corrupt)
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("notes.json")), before)
        }
    }

    @MainActor func testExternalDraftChangeBlocksSave() async throws {
        try withStore { store, root, _ in
            store.beginSession()
            let file = root.appendingPathComponent("notes.json")
            let before = try Data(contentsOf: file)
            let draft = root.appendingPathComponent("draft.json")
            let external = try JSONEncoder().encode(UUID())
            try external.write(to: draft)
            store.update(try XCTUnwrap(store.composerID), text: "In memory")
            XCTAssertEqual(try Data(contentsOf: file), before)
            XCTAssertEqual(try Data(contentsOf: draft), external)
            XCTAssertNotNil(store.error)
        }
    }

    @MainActor func testFailedDestinationCopyRollsBackWithoutChangingSource() async throws {
        try withStore { store, root, defaults in
            store.beginSession()
            let destination = root.appendingPathComponent("destination")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            // A dangling symlink is an occupied path even though fileExists returns false.
            let draft = destination.appendingPathComponent("draft.json")
            try FileManager.default.createSymbolicLink(at: draft, withDestinationURL: root.appendingPathComponent("missing"))
            XCTAssertThrowsError(try store.moveStorage(to: destination))
            XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("notes.json").path))
            XCTAssertEqual(store.storageDirectory.path, root.path)
            XCTAssertNil(defaults.string(forKey: "notesDirectory"))
            XCTAssertEqual(try NoteFile(url: root.appendingPathComponent("notes.json")).load(), store.notes)
        }
    }

    func testDuplicateNoteIDsAreRejected() throws {
        let note = Note(text: "Duplicate")
        XCTAssertThrowsError(try NoteFile.decode(JSONEncoder().encode([note, note])))
    }

    @MainActor func testCaptureSelectionIsClampedInBothDragDirections() async {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 80)
        let expected = CGRect(x: 10, y: 20, width: 90, height: 60)
        XCTAssertEqual(SelectionView.selection(from: NSPoint(x: 10, y: 20), to: NSPoint(x: 150, y: 120), in: bounds), expected)
        XCTAssertEqual(SelectionView.selection(from: NSPoint(x: 150, y: 120), to: NSPoint(x: 10, y: 20), in: bounds), expected)
        XCTAssertTrue(SelectionView.selection(from: NSPoint(x: -20, y: -20), to: NSPoint(x: -5, y: -5), in: bounds).isNull)
    }

    @MainActor func testShortcutCollisionIgnoresDisplayLabel() async {
        let hotkeys = Hotkeys()
        var duplicate = hotkeys.binding(2)
        duplicate.label = "Different display text"
        let original = hotkeys.binding(1)
        XCTAssertThrowsError(try hotkeys.set(duplicate, id: 1))
        XCTAssertEqual(hotkeys.binding(1), original)
    }

    @MainActor func testShortcutRecordingCancelsWhenFocusLeaves() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let button = ShortcutButton(title: "Original", target: nil, action: nil)
        window.contentView = button
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        button.mouseDown(with: event)
        XCTAssertEqual(button.title, "Press shortcut…")
        XCTAssertTrue(window.makeFirstResponder(nil))
        XCTAssertEqual(button.title, "Original")
    }
}
