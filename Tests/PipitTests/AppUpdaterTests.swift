import AppKit
import Sparkle
import XCTest
@testable import Pipit

final class AppUpdaterTests: XCTestCase {
    func testReleaseConfigurationUsesDailyChecksAndVerifiesBeforeExtraction() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Support/Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(info["SUFeedURL"] as? String,
                       "https://github.com/Magwest1/pipit/releases/latest/download/appcast.xml")
        XCTAssertEqual(info["SUScheduledCheckInterval"] as? Int, 86400)
        XCTAssertEqual(info["SUEnableAutomaticChecks"] as? Bool, true)
        XCTAssertEqual(info["SUVerifyUpdateBeforeExtraction"] as? Bool, true)
        XCTAssertEqual(info["SUAllowsAutomaticUpdates"] as? Bool, false)
    }

    @MainActor func testDevelopmentExecutableDoesNotStartUpdateNetworkSession() {
        let updater = AppUpdater()
        updater.start()
        XCTAssertFalse(updater.canCheckForUpdates)
        XCTAssertFalse(updater.automaticallyChecksForUpdates)
        updater.checkForUpdates()
        updater.toggleAutomaticChecks()
        XCTAssertNil(updater.availableVersion)
    }

    @MainActor func testReleaseWaitsForOneMenuClickThenInstallsAndRelaunchesWithoutConfirmation() {
        let updater = AppUpdater()
        var downloadChoices: [SPUUserUpdateChoice] = []
        updater.offerUpdate(version: "9.0.0") { downloadChoices.append($0) }
        XCTAssertTrue(downloadChoices.isEmpty, "Daily checks must never install without a menu click")
        XCTAssertEqual(updater.availableVersion, "9.0.0")
        XCTAssertEqual(updater.menuTitle, "Update to Pipit 9.0.0…")
        XCTAssertTrue(updater.canCheckForUpdates)

        updater.checkForUpdates()
        XCTAssertEqual(downloadChoices, [.install])
        XCTAssertFalse(updater.canCheckForUpdates)
        updater.checkForUpdates()
        XCTAssertEqual(downloadChoices.count, 1, "Repeated clicks must not launch another installation")
        updater.showDownloadInitiated(cancellation: {})
        updater.showDownloadDidReceiveExpectedContentLength(100)
        updater.showDownloadDidReceiveData(ofLength: 42)
        XCTAssertEqual(updater.menuTitle, "Downloading Update… 42%")
        updater.showDownloadDidStartExtractingUpdate()
        var relaunchChoices: [SPUUserUpdateChoice] = []
        updater.showReady(toInstallAndRelaunch: { relaunchChoices.append($0) })
        XCTAssertEqual(relaunchChoices, [.install], "Relaunch must proceed without a second click")
        XCTAssertEqual(updater.menuTitle, "Restarting Pipit…")
    }

    @MainActor func testFailureIsAcknowledgedWithoutDialogAndKeepsRetryInMenu() {
        let updater = AppUpdater()
        updater.offerUpdate(version: "9.0.0") { _ in }
        updater.checkForUpdates()
        var acknowledged = false
        updater.showUpdaterError(NSError(domain: "test", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Offline"]), acknowledgement: { acknowledged = true })
        updater.dismissUpdateInstallation()
        XCTAssertTrue(acknowledged)
        XCTAssertEqual(updater.lastError, "Offline")
        XCTAssertEqual(updater.menuTitle, "Retry Update…")
        XCTAssertEqual(updater.availableVersion, "9.0.0")
    }

    @MainActor func testInformationalReleaseCannotStartInstallation() {
        let updater = AppUpdater()
        var choice: SPUUserUpdateChoice?
        updater.offerUpdate(version: "9.0.0", informationOnly: true) { choice = $0 }
        XCTAssertEqual(choice, .dismiss)
        XCTAssertNotNil(updater.lastError)
    }
}
