import AppKit
import Carbon
import XCTest
@testable import Pipit

@MainActor private final class FakeBlackoutBackend: DisplayBlackoutBackend {
    var connected: [BlackoutDisplay] = [
        BlackoutDisplay(id: 1, identity: "internal", builtIn: true, mirrorRoot: 2),
        BlackoutDisplay(id: 2, identity: "external", builtIn: false, mirrorRoot: 2)
    ]
    let original = DisplayGamma(red: [0, 0.4, 1], green: [0, 0.5, 1], blue: [0, 0.6, 1])
    var writes: [(CGDirectDisplayID, DisplayGamma)] = []
    var failRead: CGDirectDisplayID?
    var failEnumeration = false
    var failWrites: Set<Int> = []
    var readCount = 0
    var readsAtFirstWrite: Int?

    func displays() throws -> [BlackoutDisplay] {
        if failEnumeration { throw CocoaError(.fileReadUnknown) }
        return connected
    }
    func gamma(for id: CGDirectDisplayID) throws -> DisplayGamma {
        readCount += 1
        if failRead == id { throw CocoaError(.fileReadUnknown) }
        return original
    }
    func setGamma(_ gamma: DisplayGamma, for id: CGDirectDisplayID) throws {
        if readsAtFirstWrite == nil { readsAtFirstWrite = readCount }
        writes.append((id, gamma))
        if failWrites.contains(writes.count) { throw CocoaError(.fileWriteUnknown) }
    }
}

final class DisplayBlackoutTests: XCTestCase {
    @MainActor func testToggleOnlyChangesExternalMemberOfBuiltInMirrorGroupAndRestoresExactGamma() async throws {
        let backend = FakeBlackoutBackend()
        backend.connected += [
            BlackoutDisplay(id: 3, identity: "extended", builtIn: false, mirrorRoot: nil),
            BlackoutDisplay(id: 4, identity: "other-mirror", builtIn: false, mirrorRoot: 4)
        ]
        let controller = DisplayBlackout(backend: backend)
        XCTAssertTrue(controller.canToggle)
        try controller.toggle()
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(backend.writes.map(\.0), [2])
        XCTAssertEqual(backend.writes[0].1, .black(count: 3))
        try controller.toggle()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(backend.writes.map(\.0), [2, 2])
        XCTAssertEqual(backend.writes[1].1, backend.original)
    }

    @MainActor func testNoMirrorRefusesWithoutChangingOutput() async {
        let backend = FakeBlackoutBackend()
        backend.connected = [BlackoutDisplay(id: 1, identity: "internal", builtIn: true, mirrorRoot: nil)]
        let controller = DisplayBlackout(backend: backend)
        XCTAssertFalse(controller.canToggle)
        XCTAssertThrowsError(try controller.toggle())
        XCTAssertTrue(backend.writes.isEmpty)
        XCTAssertFalse(controller.isActive)
    }

    @MainActor func testAllSnapshotsAreSavedBeforeAnyWrite() async throws {
        let backend = FakeBlackoutBackend()
        backend.connected.append(BlackoutDisplay(id: 3, identity: "second", builtIn: false, mirrorRoot: 2))
        let controller = DisplayBlackout(backend: backend)
        backend.failRead = 3
        XCTAssertThrowsError(try controller.toggle())
        XCTAssertTrue(backend.writes.isEmpty)
        XCTAssertFalse(controller.isActive)
        backend.failRead = nil
        backend.readCount = 0
        try controller.toggle()
        XCTAssertEqual(backend.readsAtFirstWrite, 2)
        try controller.restore()
    }

    @MainActor func testPartialActivationFailureRestoresEveryAttemptedDisplay() async {
        let backend = FakeBlackoutBackend()
        backend.connected.append(BlackoutDisplay(id: 3, identity: "second", builtIn: false, mirrorRoot: 2))
        backend.failWrites = [2]
        let controller = DisplayBlackout(backend: backend)
        XCTAssertThrowsError(try controller.toggle())
        XCTAssertEqual(backend.writes.map(\.0), [2, 3, 2, 3])
        XCTAssertEqual(backend.writes[2].1, backend.original)
        XCTAssertEqual(backend.writes[3].1, backend.original)
        XCTAssertFalse(controller.isActive)
    }

    @MainActor func testFailedRestoreRetainsSnapshotForRetry() async throws {
        let backend = FakeBlackoutBackend()
        let controller = DisplayBlackout(backend: backend)
        try controller.toggle()
        backend.failWrites = [2]
        XCTAssertThrowsError(try controller.restore())
        XCTAssertTrue(controller.isActive)
        XCTAssertTrue(controller.canToggle)
        try controller.toggle()
        XCTAssertEqual(backend.writes.last?.1, backend.original)
        XCTAssertFalse(controller.isActive)
    }

    @MainActor func testEnumerationFailureKeepsRecoveryStateAndNotifiesUI() async throws {
        let backend = FakeBlackoutBackend()
        let controller = DisplayBlackout(backend: backend)
        try controller.toggle()
        var notified = false
        controller.onChange = { notified = true }
        backend.failEnumeration = true
        XCTAssertThrowsError(try controller.restore())
        XCTAssertTrue(controller.isActive)
        XCTAssertTrue(notified)
        backend.failEnumeration = false
        try controller.restore()
        XCTAssertEqual(backend.writes.last?.1, backend.original)
    }

    @MainActor func testReconcileUsesStableIdentityAndDoesNotSnapshotBlackGamma() async throws {
        let backend = FakeBlackoutBackend()
        let controller = DisplayBlackout(backend: backend)
        try controller.toggle()
        backend.connected = [
            BlackoutDisplay(id: 1, identity: "internal", builtIn: true, mirrorRoot: 7),
            BlackoutDisplay(id: 7, identity: "external", builtIn: false, mirrorRoot: 7)
        ]
        try controller.reconcile()
        XCTAssertEqual(backend.writes.last?.0, 7)
        XCTAssertEqual(backend.writes.last?.1, .black(count: 3))
        XCTAssertEqual(backend.readCount, 1)
        try controller.restore()
        XCTAssertEqual(backend.writes.last?.0, 7)
        XCTAssertEqual(backend.writes.last?.1, backend.original)
    }

    @MainActor func testEndingMirroringRestoresAndDisconnectDoesNotAffectReplacementDisplay() async throws {
        let backend = FakeBlackoutBackend()
        let controller = DisplayBlackout(backend: backend)
        try controller.toggle()
        backend.connected[1] = BlackoutDisplay(id: 2, identity: "external", builtIn: false, mirrorRoot: nil)
        try controller.reconcile()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(backend.writes.last?.1, backend.original)
        backend.connected[1] = BlackoutDisplay(id: 2, identity: "external", builtIn: false, mirrorRoot: 2)
        try controller.toggle()
        backend.connected[1] = BlackoutDisplay(id: 2, identity: "replacement", builtIn: false, mirrorRoot: 2)
        let before = backend.writes.count
        try controller.reconcile()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(backend.writes.count, before)
    }

    @MainActor func testSleepDefersReapplicationUntilWake() async throws {
        let backend = FakeBlackoutBackend()
        let controller = DisplayBlackout(backend: backend)
        controller.startObserving()
        try controller.toggle()
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try controller.reconcile()
        XCTAssertEqual(backend.writes.count, 1)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(backend.writes.count, 2)
        XCTAssertEqual(backend.writes.last?.1, .black(count: 3))
        try controller.restore()
        XCTAssertEqual(backend.writes.last?.1, backend.original)
    }

    @MainActor func testBlackoutDefaultAndShortcutCollisionsWithBothExistingActions() async {
        let hotkeys = Hotkeys()
        XCTAssertEqual(KeyBinding.blackout.key, UInt32(kVK_ANSI_B))
        XCTAssertEqual(KeyBinding.blackout.modifiers, UInt32(controlKey | cmdKey))
        XCTAssertEqual(KeyBinding.blackout.label, "⌃⌘B")
        for other in [HotkeyAction.notes, .capture] {
            let original = hotkeys.binding(3)
            XCTAssertThrowsError(try hotkeys.set(hotkeys.binding(other.rawValue), id: 3))
            XCTAssertEqual(hotkeys.binding(3), original)
        }
        XCTAssertThrowsError(try hotkeys.set(hotkeys.binding(3), id: 1))
        XCTAssertThrowsError(try hotkeys.set(hotkeys.binding(3), id: 2))
    }

    @MainActor func testMenuIncludesBlackoutActionWithCurrentShortcutHint() async {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        let menu = NSMenu()
        delegate.menuNeedsUpdate(menu)
        let entry = menu.items.first { $0.action == NSSelectorFromString("toggleBlackout") }
        XCTAssertEqual(entry?.title, "Black Out External Displays · \(Hotkeys().binding(3).label)")
        XCTAssertTrue(entry?.target === delegate)
    }
}
