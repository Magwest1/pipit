import XCTest
@testable import PipitCore
final class NotesTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 2_000_000)
    func testExpiryAndFullRecoveryWindowAfterAbsence() {
        let old = Note(text: "snippet", now: now.addingTimeInterval(-30 * 86400))
        let cleared = Retention.sweep([old], now: now)
        XCTAssertEqual(cleared.first?.clearedAt, now)
        XCTAssertEqual(Retention.sweep(cleared, now: now.addingTimeInterval(Retention.interval - 1)).count, 1)
        XCTAssertTrue(Retention.sweep(cleared, now: now.addingTimeInterval(Retention.interval)).isEmpty)
    }
    func testPinnedAndEditingNotesSurvive() {
        let old = now.addingTimeInterval(-Retention.interval)
        let pinned = Note(text: "keep", pinned: true, now: old)
        let editing = Note(text: "draft", now: old)
        XCTAssertEqual(Retention.sweep([pinned, editing], now: now, editing: editing.id), [pinned, editing])
    }
    func testAtomicPersistenceAndCorruptionIsReported() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = NoteFile(url: directory.appendingPathComponent("notes.json"))
        XCTAssertEqual(try file.load(), [])
        let notes = [Note(text: "æøå 🐦", now: now)]
        try file.save(notes)
        XCTAssertEqual(try file.load(), notes)
        try Data("broken".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.load())
    }
    func testClipboardRaceAndCleanup() {
        XCTAssertTrue(OCRText.shouldCopy(startedAt: 3, current: 3))
        XCTAssertFalse(OCRText.shouldCopy(startedAt: 3, current: 4))
        XCTAssertEqual(OCRText.clean("  hello\r\n![image](image_1.png)\n"), "hello")
    }
}
