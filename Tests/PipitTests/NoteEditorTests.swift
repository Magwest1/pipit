import AppKit
import XCTest
@testable import Pipit

final class NoteEditorTests: XCTestCase {
    @MainActor func testAutosaveRefreshPreservesSelectionAndNewNoteResetsIt() async {
        _ = NSApplication.shared
        let view = NoteEditorTextView()
        let id = UUID()
        view.synchronize(text: "A 🐦 and æøå", noteID: id)
        let range = NSRange(location: 2, length: 2)
        view.setSelectedRange(range)
        view.synchronize(text: "A 🐦 and æøå", noteID: id)
        XCTAssertEqual(view.selectedRange(), range)
        view.synchronize(text: "A", noteID: id)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 1, length: 0))
        view.synchronize(text: "Another note", noteID: UUID())
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
    }
    @MainActor func testCommandReturnSubmitsOnlyTheFocusedEditor() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: window.contentLayoutRect)
        let first = NoteEditorTextView(frame: NSRect(x: 0, y: 100, width: 400, height: 100))
        let second = NoteEditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        root.addSubview(first); root.addSubview(second); window.contentView = root
        var firstCount = 0; var secondCount = 0
        first.onSubmit = { firstCount += 1 }; second.onSubmit = { secondCount += 1 }
        XCTAssertTrue(window.makeFirstResponder(second))
        let command = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        _ = first.performKeyEquivalent(with: command)
        XCTAssertEqual(firstCount, 0)
        XCTAssertTrue(second.performKeyEquivalent(with: command))
        XCTAssertEqual(secondCount, 1)
        second.synchronize(text: "Select this note", noteID: UUID())
        let select = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        XCTAssertTrue(second.performKeyEquivalent(with: select))
        XCTAssertEqual(second.selectedRange(), NSRange(location: 0, length: 16))
        let shift = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift,
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        _ = second.performKeyEquivalent(with: shift)
        XCTAssertEqual(secondCount, 1)
    }
}
