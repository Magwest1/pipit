import AppKit
import PipitCore
import XCTest
@testable import Pipit

final class NoteScrollInteractionTests: XCTestCase {
    @MainActor private func wheel(_ delta: Int32) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: 0, wheel2: delta, wheel3: 0))
        return try XCTUnwrap(NSEvent(cgEvent: cg))
    }
    @MainActor func testHorizontalScrollUsesContentTranslationInBothDirections() async throws {
        _ = NSApplication.shared
        for delta: Int32 in [-24, 24] {
            let motion = NoteSwipeMotion()
            let event = try wheel(delta)
            XCTAssertNotEqual(event.scrollingDeltaX, 0)
            motion.scroll(event)
            XCTAssertEqual(motion.offset, -event.scrollingDeltaX)
            motion.cancel()
        }
    }
    @MainActor func testScrollOwnershipStaysWithTheOriginalCardAcrossHitAreas() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 504),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let capture = NoteSwipeScrollCapture()
        let original = NoteSwipeMotion()
        let other = NoteSwipeMotion()
        capture.claim(original, window: window, phased: false)
        defer { capture.cancel(window: window); original.cancel(); other.cancel() }
        let event = try wheel(-24)
        XCTAssertTrue(capture.handle(event, in: window))
        // The next event may be over text, a gap, or another card: the target is still original.
        XCTAssertTrue(capture.handle(event, in: window))
        XCTAssertEqual(original.offset, -2 * event.scrollingDeltaX)
        XCTAssertEqual(other.offset, 0)
        XCTAssertFalse(capture.handle(event, in: nil))
    }
    @MainActor func testGapsBetweenCardsRemainInsideTheStackScrollView() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = NoteStore(fileURL: directory.appendingPathComponent("notes.json"))
        store.notes = [Note(text: "First saved note"), Note(text: "Second saved note"), Note(text: "Third saved note")]
        store.beginSession()
        let controller = NotesPanel(store: store)
        let root = try XCTUnwrap(controller.panel.contentView)
        root.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        root.layoutSubtreeIfNeeded()
        for topY: CGFloat in [208, 327] {
            let localPoint = NSPoint(x: 250, y: root.isFlipped ? topY : root.bounds.height - topY)
            let point = root.convert(localPoint, to: root.superview)
            let hit = try XCTUnwrap(root.hitTest(point), "Gap at \(topY) should receive events")
            var ancestor: NSView? = hit
            var stack: NSScrollView?
            while let view = ancestor {
                if let scroll = view as? NSScrollView { stack = scroll; break }
                ancestor = view.superview
            }
            XCTAssertNotNil(stack, "Gap should target the stack's scroll view, not the desktop")
            XCTAssertFalse(stack is NoteEditorScrollView, "Gap should not target a note's text editor")
        }
    }
}
