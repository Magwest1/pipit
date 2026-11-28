import XCTest
@testable import PipitCore

final class NoteSwipePolicyTests: XCTestCase {
    func testSavedCardsRevealOnlyToTheLeftAndArchiveOnlyPastTheRightThreshold() {
        XCTAssertEqual(NoteSwipePolicy.menuWidth(cardWidth: 460), 92)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: -60, cardWidth: 460, draft: false), .actions)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: -400, cardWidth: 460, draft: false), .actions)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 80, cardWidth: 460, draft: false), .closed)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 140, cardWidth: 460, draft: false), .archive)
    }
    func testDraftRevealsActionsToTheLeftAndDismissesToTheRight() {
        XCTAssertEqual(NoteSwipePolicy.destination(offset: -80, cardWidth: 460, draft: true), .actions)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 80, cardWidth: 460, draft: true), .dismiss)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: -400, cardWidth: 460, draft: true), .actions)
        XCTAssertEqual(NoteSwipePolicy.constrained(-192, cardWidth: 460, draft: true), -110, accuracy: 0.01)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 20, cardWidth: 460, draft: true), .closed)
    }
}
