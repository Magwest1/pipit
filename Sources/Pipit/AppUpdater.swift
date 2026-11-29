import AppKit
import Sparkle

/// Menu-only user driver. Sparkle still verifies and installs the signed app;
/// the menu click authorizes both downloading and relaunching it.
@MainActor final class AppUpdater: NSObject, SPUUserDriver {
    private var updater: SPUUpdater?
    private var installReply: ((SPUUserUpdateChoice) -> Void)?
    private var installRequested = false
    private var expectedBytes: UInt64 = 0
    private var receivedBytes: UInt64 = 0
    private(set) var availableVersion: String?
    private(set) var activity: String?
    private(set) var lastError: String?
    private var busy = false
    var onChange: (() -> Void)?

    var canCheckForUpdates: Bool {
        !busy && (installReply != nil || (updater?.canCheckForUpdates ?? false))
    }
    var automaticallyChecksForUpdates: Bool { updater?.automaticallyChecksForUpdates ?? false }
    var menuTitle: String {
        if let activity { return activity }
        if lastError != nil { return "Retry Update…" }
        if let availableVersion { return "Update to Pipit \(availableVersion)…" }
        return "Check for Updates…"
    }

    func start() {
        guard updater == nil,
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") is String else { return }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: nil)
        self.updater = updater
        do { try updater.start() }
        catch { fail(error) }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        if let reply = installReply {
            installReply = nil
            installRequested = true
            lastError = nil
            setActivity("Downloading Update…")
            reply(.install)
        } else {
            installRequested = lastError != nil
            lastError = nil
            updater?.checkForUpdates()
        }
    }

    func toggleAutomaticChecks() {
        guard let updater else { return }
        updater.automaticallyChecksForUpdates.toggle()
        onChange?()
    }

    private func setActivity(_ title: String) {
        busy = true
        activity = title
        onChange?()
    }

    private func fail(_ error: Error) {
        busy = false
        activity = nil
        installReply = nil
        installRequested = false
        lastError = error.localizedDescription
        onChange?()
    }

    func show(_ request: SPUUpdatePermissionRequest,
                                     reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        setActivity("Checking for Updates…")
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        offerUpdate(version: appcastItem.displayVersionString,
                    informationOnly: appcastItem.isInformationOnlyUpdate, reply: reply)
    }

    // Kept separate from Sparkle's state object so the one-click handshake can be tested.
    func offerUpdate(version: String, informationOnly: Bool = false,
                     reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard !informationOnly else {
            fail(NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "This release cannot be installed automatically. See Release Notes on GitHub."]))
            reply(.dismiss)
            return
        }
        availableVersion = version
        activity = nil
        busy = false
        lastError = nil
        if installRequested {
            setActivity("Downloading Update…")
            reply(.install)
        } else {
            installReply = reply
            onChange?()
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        availableVersion = nil
        installReply = nil
        installRequested = false
        busy = false
        activity = "Up to Date · Check Again…"
        onChange?()
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        expectedBytes = 0
        receivedBytes = 0
        setActivity("Downloading Update…")
    }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedBytes = expectedContentLength
    }
    func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedBytes += length
        guard expectedBytes > 0 else { return }
        let percent = Int(min(100, Double(receivedBytes) / Double(expectedBytes) * 100))
        setActivity("Downloading Update… \(percent)%")
    }
    func showDownloadDidStartExtractingUpdate() { setActivity("Preparing Update…") }
    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        setActivity("Restarting Pipit…")
        reply(.install)
    }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {
        setActivity("Restarting Pipit…")
    }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        availableVersion = nil
        acknowledgement()
    }
    func dismissUpdateInstallation() {
        installReply = nil
        installRequested = false
        busy = false
        if lastError == nil {
            availableVersion = nil
            if activity != "Up to Date · Check Again…" { activity = nil }
        }
        onChange?()
    }
    func showUpdateInFocus() { onChange?() }
}
