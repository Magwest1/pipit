import AppKit
import XCTest
import PipitCore
@testable import Pipit

final class NoteArchiveTests: XCTestCase {
    @MainActor func testArchiveFitsAlongsideNotesAndCollapses() async {
        let presentation = NotePanelPresentation()
        presentation.apply(true, availableWidth: 1200)
        XCTAssertEqual(presentation.columns.notes, 500)
        XCTAssertEqual(presentation.columns.archive, 320)
        XCTAssertEqual(presentation.columns.total, 820)
        presentation.apply(true, availableWidth: 700)
        XCTAssertEqual(presentation.columns.total, 700, accuracy: 0.01)
        presentation.apply(false, availableWidth: 1200)
        XCTAssertEqual(presentation.columns.total, 500)
    }

    @MainActor func testCommandNRequestsFocusWhenReusingAnEmptyDraft() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        let saved = store.add("Saved note")
        store.beginSession()
        let composer = try XCTUnwrap(store.composerID)
        store.edit(saved)
        let controller = NotesPanel(store: store)
        let previous = controller.presentation.composerFocusRequest
        let command = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: controller.panel.windowNumber, context: nil, characters: "n",
            charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45))
        XCTAssertTrue(controller.panel.performKeyEquivalent(with: command))
        XCTAssertEqual(store.composerID, composer)
        XCTAssertEqual(store.editing, composer)
        XCTAssertNotEqual(controller.presentation.composerFocusRequest, previous)
        XCTAssertEqual(store.notes.count, 2)
    }

    @MainActor func testOpeningArchiveKeepsRightEdgeAndDraftAndPurgesExpiredRecovery() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        let now = Date()
        var expired = Note(text: "Expired recovery", now: now)
        expired.clearedAt = now.addingTimeInterval(-Retention.interval - 1)
        var recent = Note(text: "Still recoverable", now: now.addingTimeInterval(-10 * 86400))
        recent.clearedAt = now.addingTimeInterval(-86400)
        store.notes = [expired, recent]
        store.beginSession()
        let draft = try XCTUnwrap(store.composerID)
        store.update(draft, text: "Unfinished thought")
        let original = try XCTUnwrap(store.notes.first { $0.id == draft })
        // Reinsert an expired record to verify opening itself sweeps the archive.
        store.notes.append(expired)
        let controller = NotesPanel(store: store)
        controller.panel.setFrame(NSRect(x: 100, y: 100, width: 500, height: 720), display: false)
        let right = controller.panel.frame.maxX
        let top = controller.panel.frame.maxY
        controller.presentation.requestArchive(true)
        XCTAssertTrue(controller.presentation.columns.showsArchive)
        XCTAssertEqual(controller.panel.frame.maxX, right, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.width, controller.presentation.columns.total, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.height, 720, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.maxY, top, accuracy: 0.01)
        XCTAssertEqual(store.composerID, draft)
        XCTAssertEqual(store.notes.first { $0.id == draft }, original)
        XCTAssertNil(store.notes.first { $0.id == expired.id })
        XCTAssertEqual(store.notes.first { $0.id == recent.id }, recent)
        store.restore(recent.id)
        XCTAssertNil(store.notes.first { $0.id == recent.id }?.clearedAt)
        XCTAssertEqual(store.composerID, draft)
        controller.presentation.requestArchive(false)
        XCTAssertEqual(controller.panel.frame.maxX, right, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.width, 500, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.height, 720, accuracy: 0.01)
        XCTAssertEqual(controller.panel.frame.maxY, top, accuracy: 0.01)
    }
}
