import XCTest
import PipitCore
@testable import Pipit

final class NoteSessionTests: XCTestCase {
    @MainActor func testDismissReopenAndRestartPreserveTheDraft() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        store.beginSession()
        let first = try XCTUnwrap(store.composerID)
        store.newDraft()
        XCTAssertEqual(store.composerID, first)
        store.update(first, text: "Keep this thought")
        store.dismiss()
        store.beginSession()
        XCTAssertEqual(store.composerID, first)
        XCTAssertEqual(store.notes.first(where: { $0.id == first })?.text, "Keep this thought")
        XCTAssertEqual(store.notes.count, 1)
        let restarted = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        restarted.beginSession()
        XCTAssertEqual(restarted.composerID, first)
        XCTAssertEqual(restarted.notes.first(where: { $0.id == first })?.text, "Keep this thought")
        store.dismiss()
        XCTAssertEqual(try NoteFile(url: root.appendingPathComponent("notes.json")).load().count, 1)
    }
    @MainActor func testEditingDoesNotRenewExpiryAndClearedNotesRestore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        let old = Note(text: "Earlier thought", now: Date().addingTimeInterval(-86400))
        store.notes = [old]
        store.beginSession()
        let draft = store.composerID
        store.edit(old.id)
        XCTAssertEqual(store.composerID, draft)
        XCTAssertEqual(store.editing, old.id)
        XCTAssertEqual(store.notes.count, 2)
        XCTAssertEqual(store.notes.first(where: { $0.id == old.id })?.lastUsed, old.lastUsed)
        store.clear(old.id)
        store.newDraft()
        XCTAssertNotNil(store.notes.first(where: { $0.id == old.id })?.clearedAt)
        store.restore(old.id)
        XCTAssertNil(store.notes.first(where: { $0.id == old.id })?.clearedAt)
        XCTAssertGreaterThan(store.notes.first(where: { $0.id == old.id })!.lastUsed, old.lastUsed)
    }
    @MainActor func testSubmitStoresComposerAndRejectsEmptyNotes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("notes.json")
        let store = NoteStore(fileURL: file)
        store.beginSession()
        let first = try XCTUnwrap(store.composerID)
        XCTAssertFalse(store.submit(first))
        XCTAssertEqual(store.composerID, first)
        store.update(first, text: "A thought\nwith a second line")
        XCTAssertTrue(store.submit(first))
        XCTAssertNotEqual(store.composerID, first)
        XCTAssertEqual(try NoteFile(url: file).load().first(where: { $0.id == first })?.text, "A thought\nwith a second line")
    }
    @MainActor func testInlineSubmitPreservesTheUnfinishedComposer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(fileURL: root.appendingPathComponent("notes.json"))
        let old = Note(text: "Earlier thought")
        store.notes = [old]
        store.beginSession()
        let composer = try XCTUnwrap(store.composerID)
        store.update(composer, text: "Unfinished draft")
        store.edit(old.id)
        store.update(old.id, text: "Edited right here")
        XCTAssertTrue(store.submit(old.id))
        XCTAssertEqual(store.composerID, composer)
        XCTAssertEqual(store.notes.first(where: { $0.id == composer })?.text, "Unfinished draft")
        XCTAssertEqual(store.notes.first(where: { $0.id == old.id })?.text, "Edited right here")
        XCTAssertEqual(store.editing, composer)
    }

}
