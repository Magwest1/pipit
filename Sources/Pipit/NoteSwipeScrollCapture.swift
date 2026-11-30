import AppKit

/// Owns one horizontal scroll sequence independently of the moving card's hit area.
@MainActor final class NoteSwipeScrollCapture {
    static let shared = NoteSwipeScrollCapture()
    private weak var owner: NoteSwipeMotion?
    private weak var window: NSWindow?
    private var monitor: Any?
    private var phased = false
    private var finishing = false
    private var cursorLocked = false
    private var expiry: Task<Void, Never>?

    func claim(_ motion: NoteSwipeMotion, window: NSWindow, phased: Bool) {
        reset()
        owner = motion; self.window = window; self.phased = phased
        if window.isVisible {
            window.disableCursorRects()
            NSCursor.closedHand.push(); cursorLocked = true
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.handle(event, in: event.window)
            }
            return handled ? nil : event
        }
    }
    /// `eventWindow` is explicit so ownership can be tested without posting OS input.
    func handle(_ event: NSEvent, in eventWindow: NSWindow?) -> Bool {
        guard let window, eventWindow === window else { return false }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            reset(); return false
        }
        if !event.momentumPhase.isEmpty {
            if event.momentumPhase.contains(.ended) { reset() }
            else { expireAfterPause() }
            return true
        }
        if finishing { reset(); return false }
        guard let owner else { reset(); return false }
        owner.scroll(event)
        return true
    }
    func finish(_ motion: NoteSwipeMotion) {
        guard owner === motion else { return }
        unlockCursor()
        if phased { finishing = true; expireAfterPause() }
        else { reset() }
    }
    func cancel(owner motion: NoteSwipeMotion) {
        guard owner === motion else { return }
        if finishing { owner = nil; unlockCursor() }
        else { reset() }
    }
    func cancel(window candidate: NSWindow) {
        if window === candidate { reset() }
    }
    private func expireAfterPause() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            self?.reset()
        }
    }
    private func unlockCursor() {
        guard cursorLocked else { return }
        window?.enableCursorRects()
        NSCursor.pop(); cursorLocked = false
    }
    private func reset() {
        expiry?.cancel(); expiry = nil
        unlockCursor()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        owner = nil; window = nil; finishing = false; phased = false
    }
}
