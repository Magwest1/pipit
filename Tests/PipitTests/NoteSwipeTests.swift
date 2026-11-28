import XCTest
@testable import Pipit

final class NoteSwipeTests: XCTestCase {
    @MainActor func testDraftGestureDismissesWithoutCallingArchive() async {
        let motion = NoteSwipeMotion()
        motion.draft = true; motion.reduceMotion = true
        var hidden = 0; var archived = 0
        motion.dismiss = { hidden += 1 }; motion.archive = { archived += 1 }
        motion.drag(-80); motion.end()
        XCTAssertEqual(hidden, 1)
        XCTAssertEqual(archived, 0)
        XCTAssertEqual(motion.offset, 0)
    }
    @MainActor func testDraftRightSwipeRevealsActionsWithoutSavingArchivingOrHiding() async {
        let motion = NoteSwipeMotion()
        motion.draft = true; motion.reduceMotion = true
        var hidden = 0; var archived = 0
        motion.dismiss = { hidden += 1 }; motion.archive = { archived += 1 }
        motion.drag(200); motion.end()
        XCTAssertEqual(motion.offset, 92)
        XCTAssertEqual(hidden, 0)
        XCTAssertEqual(archived, 0)
        motion.drag(-70); motion.end()
        XCTAssertEqual(motion.offset, 0)
        motion.drag(80); motion.end(cancelled: true)
        XCTAssertEqual(motion.offset, 0)
    }
    @MainActor func testRevealedTrayClosesAndCancelledRightSwipeCannotArchive() async {
        let motion = NoteSwipeMotion()
        motion.reduceMotion = true
        var archived = 0; motion.archive = { archived += 1 }
        motion.drag(-70); motion.end()
        XCTAssertEqual(motion.offset, -92)
        motion.drag(70); motion.end()
        XCTAssertEqual(motion.offset, 0)
        motion.drag(200); motion.end(cancelled: true)
        XCTAssertEqual(motion.offset, 0)
        XCTAssertEqual(archived, 0)
        motion.cancel()
    }
    @MainActor func testACommittedArchiveStillCompletesWhenThePanelHides() async {
        let motion = NoteSwipeMotion()
        motion.reduceMotion = true
        let archived = expectation(description: "Archive callback completes")
        motion.archive = { archived.fulfill() }
        motion.drag(140); motion.end()
        motion.cancel()
        await fulfillment(of: [archived], timeout: 1)
    }

}
