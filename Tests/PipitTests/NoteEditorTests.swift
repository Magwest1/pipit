import AppKit
import XCTest
@testable import Pipit

final class NoteEditorTests: XCTestCase {
    @MainActor func testOverflowMeasurementIncludesWrappedAndTrailingLines() async {
        _ = NSApplication.shared
        let short = NoteTextEditor.contentHeight("A short note", fontSize: 16, width: 424)
        XCTAssertLessThan(short, 80, "A compact card should not show Read more for a short note")
        let multiline = NoteTextEditor.contentHeight(String(repeating: "Line\n", count: 12), fontSize: 16, width: 424)
        XCTAssertGreaterThan(multiline, 160, "Long notes must overflow both card sizes")
        let text = String(repeating: "A wrapped note with several words. ", count: 10)
        XCTAssertGreaterThan(NoteTextEditor.contentHeight(text, fontSize: 16, width: 200),
                             NoteTextEditor.contentHeight(text, fontSize: 16, width: 424))
        XCTAssertGreaterThan(NoteTextEditor.contentHeight("Line\n", fontSize: 16, width: 424),
                             NoteTextEditor.contentHeight("Line", fontSize: 16, width: 424))
    }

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
    @MainActor func testEditorsHaveIndependentUndoHistories() async {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: window.contentLayoutRect)
        let first = NoteEditorTextView(frame: NSRect(x: 0, y: 100, width: 400, height: 100))
        let second = NoteEditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        first.allowsUndo = true; second.allowsUndo = true
        root.addSubview(first); root.addSubview(second); window.contentView = root
        first.synchronize(text: "First", noteID: UUID())
        second.synchronize(text: "Second", noteID: UUID())
        XCTAssertTrue(window.makeFirstResponder(first))
        first.insertText(" edit", replacementRange: NSRange(location: 5, length: 0))
        first.breakUndoCoalescing()
        XCTAssertTrue(first.undoManager?.canUndo == true)
        XCTAssertFalse(second.undoManager?.canUndo == true, "Another card must not undo the first card's changes")
        second.synchronize(text: "New card", noteID: UUID())
        XCTAssertTrue(first.undoManager?.canUndo == true, "Creating a card must not clear another card's undo")
        first.undoManager?.undo()
        XCTAssertEqual(first.string, "First")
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
