import AppKit
import ScreenCaptureKit

@MainActor final class RegionCapture {
    var onCancel: (() -> Void)?
    private var windows: [NSWindow] = []
    private var completion: ((NSScreen, CGRect) -> Void)?
    func begin(completion: @escaping (NSScreen, CGRect) -> Void) {
        cancel(); self.completion = completion
        for screen in NSScreen.screens {
            let window = ScratchPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.level = .screenSaver; window.backgroundColor = .clear; window.isOpaque = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.done = { [weak self] rect in
                guard let self else { return }
                let callback = self.completion; self.cancel()
                if let rect, rect.width >= 3, rect.height >= 3 { callback?(screen, rect) }
                else { self.onCancel?() }
            }
            window.contentView = view; windows.append(window); window.orderFrontRegardless()
            window.makeKey(); window.makeFirstResponder(view)
        }
    }
    func cancel() { windows.forEach { $0.orderOut(nil) }; windows.removeAll(); completion = nil }
    func image(screen: NSScreen, rect: CGRect) async throws -> CGImage {
        // Allow the overlay's removal to reach the compositor.
        try await Task.sleep(for: .milliseconds(120))
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw NSError(domain: "Pipit", code: 2, userInfo: [NSLocalizedDescriptionKey: "The selected display is no longer available."])
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: rect.minX, y: screen.frame.height - rect.maxY, width: rect.width, height: rect.height)
        config.width = max(1, Int(rect.width * screen.backingScaleFactor))
        config.height = max(1, Int(rect.height * screen.backingScaleFactor))
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

final class SelectionView: NSView {
    var done: ((CGRect?) -> Void)?
    private var start: NSPoint?
    private var end: NSPoint?
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil); end = start; needsDisplay = true }
    override func mouseDragged(with event: NSEvent) { end = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        end = convert(event.locationInWindow, from: nil)
        guard let start, let end else { done?(nil); return }
        let rect = Self.selection(from: start, to: end, in: bounds)
        done?(rect.isNull || rect.isEmpty ? nil : rect)
    }
    static func selection(from start: NSPoint, to end: NSPoint, in bounds: CGRect) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y)).intersection(bounds)
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { done?(nil) } }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill(); bounds.fill()
        let text = "Drag to capture text · Esc to cancel"
        (text as NSString).draw(at: NSPoint(x: 30, y: bounds.height - 60), withAttributes: [
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 18, weight: .medium)])
        if let start, let end {
            let rect = CGRect(x: min(start.x,end.x), y: min(start.y,end.y), width: abs(end.x-start.x), height: abs(end.y-start.y))
            NSColor.white.withAlphaComponent(0.18).setFill(); rect.fill()
            NSColor.white.setStroke(); let path = NSBezierPath(rect: rect); path.lineWidth = 2; path.stroke()
        }
    }
}
