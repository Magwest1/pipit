import XCTest
import PipitCore
@testable import Pipit

final class NoteSessionTests: XCTestCase {
    @MainActor func testOpeningStartsFreshAndReusesAnEmptyComposer() async throws {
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
        XCTAssertNotEqual(store.composerID, first)
        XCTAssertEqual(store.notes.first(where: { $0.id == first })?.text, "Keep this thought")
        XCTAssertEqual(store.notes.count, 2)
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
        store.edit(old.id)
        XCTAssertEqual(store.composerID, old.id)
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(store.notes[0].lastUsed, old.lastUsed)
        store.clear(old.id)
        store.newDraft()
        XCTAssertNotNil(store.notes.first(where: { $0.id == old.id })?.clearedAt)
        store.restore(old.id)
        XCTAssertNil(store.notes.first(where: { $0.id == old.id })?.clearedAt)
        XCTAssertGreaterThan(store.notes.first(where: { $0.id == old.id })!.lastUsed, old.lastUsed)
    }
}
