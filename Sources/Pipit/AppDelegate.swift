import AppKit
import ServiceManagement
import ImageIO

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let store = NoteStore()
    private lazy var notes = NotesPanel(store: store)
    private let hotkeys = Hotkeys()
    private let capture = RegionCapture()
    private let ocr = OCRService()
    private var settings: NSWindow?
    private var sweepTimer: Timer?
    private var pressure: DispatchSourceMemoryPressure?
    private var status = "Ready"
    private var latestText: String?
    private var capturePending = false
    private var operation: Task<Void, Never>?
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "bird", accessibilityDescription: "Pipit")
        item.button?.toolTip = "Pipit · Quick notes and local OCR"
        let menu = NSMenu(); menu.autoenablesItems = false; menu.delegate = self; item.menu = menu
        hotkeys.action = { [weak self] id in id == 1 ? self?.notes.toggle() : self?.startCapture() }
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
        add("Capture Text · \(hotkeys.binding(2).label)", #selector(captureText), to: menu).isEnabled = !ocr.busy && !capturePending
        if ocr.busy { add("Cancel OCR", #selector(cancelOCR), to: menu) }
        if latestText != nil {
            add("Copy Last OCR Result", #selector(copyLast), to: menu)
            add("Add Last OCR Result to Notes", #selector(saveLast), to: menu)
        }
        menu.addItem(.separator())
        add(ocr.installed ? "Reinstall OCR Model…" : "Install OCR Model… (2.02 GB)", #selector(installModel), to: menu).isEnabled = !ocr.busy
        add("Settings…", #selector(showSettings), to: menu)
        let login = add("Launch at Login", #selector(toggleLogin), to: menu)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add("Quit Pipit", #selector(quit), to: menu).keyEquivalent = "q"
    }
    @discardableResult private func add(_ title: String, _ selector: Selector, to menu: NSMenu) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: selector, keyEquivalent: ""); entry.target = self; menu.addItem(entry); return entry
    }
    private func setStatus(_ value: String) {
        status = value; item?.button?.toolTip = "Pipit · \(value)"
        item?.button?.image = NSImage(systemSymbolName: ocr.busy ? "text.viewfinder" : "bird", accessibilityDescription: value)
    }
    @objc private func restoreNotes() { notes.showArchive() }
    @objc private func toggleNotes() { notes.toggle() }
    @objc private func captureText() { startCapture() }
    private func startCapture() {
        guard !ocr.busy, !capturePending else { return }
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
                    let path = FileManager.default.temporaryDirectory.appendingPathComponent("pipit-\(UUID().uuidString).png")
                    temporary = path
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
                    if NSPasteboard.general.changeCount == clipboardVersion {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                        self.setStatus("Text copied")
                    } else { self.setStatus("Text ready · Copy Last OCR Result") }
                } catch { self.setStatus(error.localizedDescription) }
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
        guard !ocr.busy else { return }
        let alert = NSAlert(); alert.messageText = "Install local OCR?"
        alert.informativeText = "Download LightOnOCR-3-1B (about 2.02 GB). After installation, screenshots are processed on this Mac."
        alert.addButton(withTitle: "Download"); alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        operation = Task {
            defer { operation = nil }
            do { try await ocr.install(); setStatus("OCR ready") }
            catch { setStatus(error.localizedDescription) }
        }
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { showError(error.localizedDescription) }
    }
    @objc private func showSettings() {
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 245),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Pipit Settings"; window.isReleasedWhenClosed = false
            let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 20
            stack.translatesAutoresizingMaskIntoConstraints = false; window.contentView?.addSubview(stack)
            for (id, title): (UInt32, String) in [(1, "Quick Notes"), (2, "Capture Text")] {
                let button = ShortcutButton(title: hotkeys.binding(id).label, target: nil, action: nil)
                button.bezelStyle = .rounded
                button.onRecord = { [weak self, weak button] value in
                    guard let self else { return }
                    do { try self.hotkeys.set(value, id: id); button?.title = value.label }
                    catch { self.showError(error.localizedDescription) }
                }
                stack.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: title), button]))
            }
            let info = NSTextField(wrappingLabelWithString: "Click a shortcut to change it. Escape cancels.\n\nUnpinned notes clear after 7 days without editing or copying. Recover them for another 7 days.")
            info.font = .systemFont(ofSize: 12); info.textColor = .secondaryLabelColor; stack.addArrangedSubview(info)
            NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 24),
                                         stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -24),
                                         stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 24)])
            window.center(); settings = window
        }
        NSApp.activate(ignoringOtherApps: true); settings?.makeKeyAndOrderFront(nil)
    }
    private func showError(_ message: String) {
        let alert = NSAlert(); alert.messageText = "Pipit"; alert.informativeText = message; alert.runModal()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { operation?.cancel(); ocr.cancel(); notes.hide(); store.save() }
}
