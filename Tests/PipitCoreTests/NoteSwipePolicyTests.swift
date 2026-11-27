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
    func testDraftSwipesOnlyDismissAndNeverArchiveOrRevealActions() {
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 80, cardWidth: 460, draft: true), .dismiss)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: -80, cardWidth: 460, draft: true), .dismiss)
        XCTAssertEqual(NoteSwipePolicy.destination(offset: 20, cardWidth: 460, draft: true), .closed)
    }
}
