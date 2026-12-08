import AppKit
import ServiceManagement
import ImageIO
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var item: NSStatusItem!
    private let updateDot = UpdateDot()
    private let store = NoteStore()
    private lazy var notes = NotesPanel(store: store)
    private let hotkeys = Hotkeys()
    private let blackout = DisplayBlackout()
    private let capture = RegionCapture()
    private let ocr = OCRService()
    private let updater = AppUpdater()
    private var settings: NSWindow?
    private var sweepTimer: Timer?
    private var pressure: DispatchSourceMemoryPressure?
    private var status = "Ready"
    private var latestText: String?
    private var capturePending = false
    private var operation: Task<Void, Never>?
    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        notes.panel.onSettings = { [weak self] in self?.showSettings() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "bird", accessibilityDescription: "Pipit")
        item.button?.toolTip = "Pipit · Quick notes and local OCR"
        let menu = NSMenu(); menu.autoenablesItems = false; menu.delegate = self; item.menu = menu
        if let button = item.button {
            updateDot.wantsLayer = true
            updateDot.layer?.backgroundColor = NSColor.systemBlue.cgColor
            updateDot.layer?.cornerRadius = 3
            updateDot.translatesAutoresizingMaskIntoConstraints = false
            updateDot.isHidden = true
            button.addSubview(updateDot)
            NSLayoutConstraint.activate([
                updateDot.widthAnchor.constraint(equalToConstant: 6),
                updateDot.heightAnchor.constraint(equalToConstant: 6),
                updateDot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -2),
                updateDot.topAnchor.constraint(equalTo: button.topAnchor, constant: 2)
            ])
        }
        updater.onChange = { [weak self] in self?.refreshStatusIcon() }
        updater.start()
        blackout.onChange = { [weak self] in self?.refreshStatusIcon() }
        blackout.onError = { [weak self] in self?.setStatus("Blackout: \($0)") }
        blackout.startObserving()
        hotkeys.action = { [weak self] id in
            switch HotkeyAction(rawValue: id) {
            case .notes: self?.notes.toggle()
            case .capture: self?.startCapture()
            case .blackout: self?.toggleBlackout()
            case nil: break
            }
        }
        do { try hotkeys.register() } catch { showError(error.localizedDescription) }
        ocr.onStatus = { [weak self] in self?.setStatus($0) }
        store.sweep()
        sweepTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.store.sweep() }
        }
        pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure?.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self, !self.ocr.busy else { return }; self.ocr.cancel()
            }
        }
        pressure?.resume()
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched"); notes.show()
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = NSMenuItem(title: status, action: nil, keyEquivalent: ""); state.isEnabled = false; menu.addItem(state)
        menu.addItem(.separator())
        add("Quick Notes · \(hotkeys.binding(1).label)", #selector(toggleNotes), to: menu)
        add("Restore Notes…", #selector(restoreNotes), to: menu)
        add("Capture Text · \(hotkeys.binding(2).label)", #selector(captureText), to: menu).isEnabled = operation == nil && !ocr.busy && !capturePending
        let blackoutEntry = add("\(blackout.isActive ? "Restore External Displays" : "Black Out External Displays") · \(hotkeys.binding(3).label)",
                                #selector(toggleBlackout), to: menu)
        blackoutEntry.isEnabled = blackout.canToggle
        blackoutEntry.state = blackout.isActive ? .on : .off
        if ocr.busy || operation != nil { add("Cancel OCR", #selector(cancelOCR), to: menu) }
        if latestText != nil {
            add("Copy Last OCR Result", #selector(copyLast), to: menu)
            add("Add Last OCR Result to Notes", #selector(saveLast), to: menu)
        }
        menu.addItem(.separator())
        add(ocr.installed ? "Reinstall OCR Model…" : "Install OCR Model… (2.02 GB)", #selector(installModel), to: menu).isEnabled = operation == nil && !ocr.busy
        add("Settings…", #selector(showSettings), to: menu).keyEquivalent = ","
        let login = add("Launch at Login", #selector(toggleLogin), to: menu)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(updater.menuTitle, #selector(checkForUpdates), to: menu).isEnabled = updater.canCheckForUpdates
        if let error = updater.lastError {
            let failure = NSMenuItem(title: "Update failed: \(error)", action: nil, keyEquivalent: "")
            failure.isEnabled = false
            menu.addItem(failure)
        }
        let automatic = add("Check for Updates Daily", #selector(toggleUpdateChecks), to: menu)
        automatic.state = updater.automaticallyChecksForUpdates ? .on : .off
        automatic.isEnabled = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") is String
        add("Release Notes on GitHub…", #selector(openReleases), to: menu)
        menu.addItem(.separator())
        add("Quit Pipit", #selector(quit), to: menu).keyEquivalent = "q"
    }
    @discardableResult private func add(_ title: String, _ selector: Selector, to menu: NSMenu) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: selector, keyEquivalent: ""); entry.target = self; menu.addItem(entry); return entry
    }
    private func setStatus(_ value: String) {
        status = value
        refreshStatusIcon()
    }
    private func refreshStatusIcon() {
        let update = updater.availableVersion.map { "Update to Pipit \($0) available" }
        let symbol = blackout.isActive ? "display.trianglebadge.exclamationmark" : (ocr.busy ? "text.viewfinder" : "bird")
        let blackoutStatus = blackout.isActive ? " · External displays blacked out" : ""
        updateDot.isHidden = update == nil
        item?.button?.toolTip = "Pipit · \(status)" + blackoutStatus + (update.map { " · \($0)" } ?? "")
        item?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: blackout.isActive ? "External displays blacked out" : (update ?? status))
        for entry in item?.menu?.items ?? [] where entry.action == #selector(checkForUpdates) {
            entry.title = updater.menuTitle
            entry.isEnabled = updater.canCheckForUpdates
        }
    }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(checkForUpdates) ? updater.canCheckForUpdates : true
    }
    @objc private func toggleUpdateChecks() { updater.toggleAutomaticChecks() }
    @objc private func openReleases() {
        NSWorkspace.shared.open(URL(string: "https://github.com/Magwest1/pipit/releases/latest")!)
    }
    @objc private func restoreNotes() { notes.showArchive() }
    @objc private func toggleNotes() { notes.toggle() }
    @objc private func captureText() { startCapture() }
    @objc private func toggleBlackout() {
        do { try blackout.toggle() }
        catch { showError(error.localizedDescription) }
    }
    private func startCapture() {
        guard operation == nil, !ocr.busy, !capturePending else { return }
        guard ocr.installed else { installModel(); return }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            showError("Allow Pipit in System Settings → Privacy & Security → Screen Recording, then try Capture Text again."); return
        }
        notes.hide(); settings?.orderOut(nil); capturePending = true
        capture.begin { [weak self] screen, rect in
            guard let self else { return }
            self.capturePending = false
            self.operation = Task {
                let clipboardVersion = NSPasteboard.general.changeCount
                var temporary: URL?
                defer { if let temporary { try? FileManager.default.removeItem(at: temporary) }; self.operation = nil }
                do {
                    let image = try await self.capture.image(screen: screen, rect: rect)
                    try Task.checkCancellation()
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pipit-\(UUID().uuidString)", isDirectory: true)
                    temporary = directory
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                            attributes: [.posixPermissions: 0o700])
                    let path = directory.appendingPathComponent("capture.png")
                    guard let destination = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil) else {
                        throw NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not prepare the screenshot."])
                    }
                    CGImageDestinationAddImage(destination, image, nil)
                    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
                    let text = try await self.ocr.extract(path)
                    try Task.checkCancellation()
                    guard !text.isEmpty else { self.setStatus("No text found"); return }
                    self.latestText = text
                    self.store.add(text, edit: false)
                    if NSPasteboard.general.changeCount == clipboardVersion {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                        self.setStatus("Text copied")
                    } else { self.setStatus("Text ready · Copy Last OCR Result") }
                    if let error = self.store.error {
                        self.setStatus("Text ready · notes could not be saved")
                        self.showError(error)
                    }
                } catch {
                    self.setStatus(Task.isCancelled ? "OCR cancelled" : error.localizedDescription)
                }
            }
        }
        // Cancellation from the selection view also releases the pending state.
        capture.onCancel = { [weak self] in self?.capturePending = false }
    }
    @objc private func cancelOCR() { operation?.cancel(); ocr.cancel(); setStatus("OCR cancelled") }
    @objc private func copyLast() {
        guard let latestText else { return }; NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(latestText, forType: .string); setStatus("Text copied")
    }
    @objc private func saveLast() { if let latestText { store.add(latestText); notes.show() } }
    @objc private func installModel() {
        guard operation == nil, !ocr.busy, !capturePending else { return }
        let alert = NSAlert(); alert.messageText = "Install local OCR?"
        alert.informativeText = "Download LightOnOCR-3-1B (about 2.02 GB). After installation, screenshots are processed on this Mac."
        alert.addButton(withTitle: "Download"); alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        operation = Task {
            defer { operation = nil }
            do { try await ocr.install(); setStatus("OCR ready") }
            catch { setStatus(Task.isCancelled ? "OCR cancelled" : error.localizedDescription) }
        }
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { showError(error.localizedDescription) }
    }
    func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Pipit")
        add("Settings…", #selector(showSettings), to: appMenu).keyEquivalent = ","
        add("Check for Updates…", #selector(checkForUpdates), to: appMenu)
        appMenu.addItem(.separator())
        add("Quit Pipit", #selector(quit), to: appMenu).keyEquivalent = "q"
        appItem.submenu = appMenu; main.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
                                     ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu; main.addItem(editItem)
        NSApp.mainMenu = main
    }
    @objc private func showSettings() {
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 560),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Pipit Settings"; window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(store: store, hotkeys: hotkeys,
                showError: { [weak self] in self?.showError($0) }))
            window.center(); settings = window
        }
        notes.hide()
        NSApp.activate(ignoringOtherApps: true); settings?.makeKeyAndOrderFront(nil)
    }
    private func showError(_ message: String) {
        let alert = NSAlert(); alert.messageText = "Pipit"; alert.informativeText = message; alert.runModal()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        do { try blackout.restore() }
        catch { CGDisplayRestoreColorSyncSettings() }
        operation?.cancel(); ocr.cancel(); notes.hide(); store.save()
    }
}

/// The badge must not intercept clicks on the status item underneath it.
private final class UpdateDot: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
