import AppKit
import SwiftUI
import PipitCore

@MainActor final class NoteSwipeMotion: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published private(set) var removing = false
    var width: CGFloat = 460
    var draft = false
    var reduceMotion = false
    var archive: () -> Void = {}
    var dismiss: () -> Void = {}
    private var startOffset: CGFloat = 0
    private var wheelTranslation: CGFloat = 0
    private var dragging = false
    private var wheelEnd: Task<Void, Never>?
    private var removal: Task<Void, Never>?

    func drag(_ translation: CGFloat) {
        guard !removing else { return }
        if !dragging { begin() }
        offset = NoteSwipePolicy.constrained(startOffset + translation, cardWidth: width, draft: draft)
    }
    func end(cancelled: Bool = false) {
        guard !removing, dragging else { return }
        dragging = false
        wheelEnd?.cancel()
        NoteSwipeScrollCapture.shared.finish(self)
        let target = cancelled ? NoteSwipeDestination.closed : NoteSwipePolicy.destination(offset: offset, cardWidth: width, draft: draft)
        switch target {
        case .closed: close()
        case .actions:
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88)) {
                offset = (draft ? 1 : -1) * NoteSwipePolicy.menuWidth(cardWidth: width)
            }
        case .dismiss:
            dismiss(); offset = 0
        case .archive:
            removing = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { offset = width }
            removal = Task { [weak self] in
                guard let self else { return }
                if !self.reduceMotion {
                    do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                }
                self.archive(); self.removing = false
            }
        }
    }
    func scroll(_ event: NSEvent) {
        // Finish at finger-up; inertial events must not start a second action.
        guard event.momentumPhase.isEmpty, !removing else { return }
        if event.phase.contains(.began) || !dragging {
            begin(); wheelTranslation = 0
            if let window = event.window {
                NoteSwipeScrollCapture.shared.claim(self, window: window, phased: !event.phase.isEmpty)
            }
        }
        // AppKit already applies the user's Natural Scrolling preference.
        // Scroll coordinates run opposite to the card's visual translation.
        wheelTranslation -= event.scrollingDeltaX
        drag(wheelTranslation)
        if event.phase.contains(.cancelled) { end(cancelled: true) }
        else if event.phase.contains(.ended) { end() }
        else if event.phase.isEmpty {
            wheelEnd?.cancel()
            wheelEnd = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                self?.end()
            }
        }
    }
    private func begin() {
        startOffset = offset; dragging = true
        NotificationCenter.default.post(name: .pipitNoteSwipeBegan, object: self)
    }
    func close() {
        guard !removing else { return }
        wheelEnd?.cancel(); dragging = false
        NoteSwipeScrollCapture.shared.cancel(owner: self)
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88)) { offset = 0 }
    }
    func cancel() {
        wheelEnd?.cancel()
        NoteSwipeScrollCapture.shared.cancel(owner: self)
        guard !removing else { return }
        removal?.cancel(); dragging = false; offset = 0
    }
}

/// Locks only genuinely horizontal scrolling; normal vertical scrolling passes through.
final class NoteHorizontalScrollRouter {
    private var horizontal: Bool?
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    func route(_ event: NSEvent, to handler: ((NSEvent) -> Void)?) -> Bool {
        guard let handler else { return false }
        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return false }
            handler(event); return true
        }
        if event.phase.contains(.began) { horizontal = nil; x = 0; y = 0 }
        if horizontal == nil {
            x += event.scrollingDeltaX; y += event.scrollingDeltaY
            if max(abs(x), abs(y)) >= 4 { horizontal = abs(x) > abs(y) }
        }
        let routed = horizontal == true
        if routed { handler(event) }
        if event.momentumPhase.contains(.ended) { horizontal = nil }
        return routed
    }
}

struct NoteCardDragSurface: NSViewRepresentable {
    let drag: (CGFloat) -> Void
    let end: () -> Void
    let tap: () -> Void
    let scroll: (NSEvent) -> Void
    var menu: (() -> NSMenu)?
    func makeNSView(context: Context) -> NoteCardDragView { NoteCardDragView() }
    func updateNSView(_ view: NoteCardDragView, context: Context) {
        view.drag = drag; view.end = end; view.tap = tap; view.scroll = scroll; view.menuBuilder = menu
    }
}

final class NoteCardDragView: NSView {
    var drag: ((CGFloat) -> Void)?
    var end: (() -> Void)?
    var tap: (() -> Void)?
    var scroll: ((NSEvent) -> Void)?
    var menuBuilder: (() -> NSMenu)?
    override func menu(for event: NSEvent) -> NSMenu? { menuBuilder?() }
    private var origin: NSPoint?
    private var moved = false
    private let router = NoteHorizontalScrollRouter()
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { origin = event.locationInWindow; moved = false }
    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let dx = event.locationInWindow.x - origin.x
        let dy = event.locationInWindow.y - origin.y
        if moved || (abs(dx) > 4 && abs(dx) >= abs(dy)) { moved = true; NSCursor.closedHand.set(); drag?(dx) }
    }
    override func mouseUp(with event: NSEvent) { origin = nil; NSCursor.openHand.set(); if moved { end?() } else { tap?() } }
    override func scrollWheel(with event: NSEvent) {
        if !router.route(event, to: scroll) { nextResponder?.scrollWheel(with: event) }
    }
}

private struct NoteColumnWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 500 }

private struct NoteSwipePreviewKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    var noteColumnWidth: CGFloat {
        get { self[NoteColumnWidthKey.self] }
        set { self[NoteColumnWidthKey.self] = newValue }
    }
    var noteSwipePreviewOffset: CGFloat? {
        get { self[NoteSwipePreviewKey.self] }
        set { self[NoteSwipePreviewKey.self] = newValue }
    }
}

struct SwipeNoteCard<Content: View>: View {
    let draft: Bool
    let height: CGFloat
    let copy: () -> Void
    let archive: () -> Void
    let openArchive: () -> Void
    let dismiss: () -> Void
    var menu: (() -> NSMenu)?
    let content: (@escaping (NSEvent) -> Void) -> Content
    @StateObject private var motion = NoteSwipeMotion()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noteSwipePreviewOffset) private var previewOffset
    @Environment(\.noteColumnWidth) private var columnWidth
    private var width: CGFloat { columnWidth - 40 }
    private var offset: CGFloat { previewOffset ?? motion.offset }
    private var menuWidth: CGFloat { NoteSwipePolicy.menuWidth(cardWidth: width) }
    var body: some View {
        ZStack(alignment: draft ? .leading : .trailing) {
            if (!draft && abs(offset) > 0.1) || (draft && offset > 0.1) {
                (scheme == .dark ? Color(red: 0.13, green: 0.18, blue: 0.21) : Color(red: 0.88, green: 0.93, blue: 0.95))
                if !draft && offset > 0 {
                    Text("Archive").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 18)
                } else {
                    HStack(spacing: 0) {
                        trayButton("Copy") { copy(); motion.close() }
                        Rectangle().fill(.primary.opacity(0.08)).frame(width: 0.5)
                        trayButton("Archive") { motion.close(); openArchive() }
                    }
                    .frame(width: menuWidth)
                    .opacity(min(1, abs(offset) / menuWidth))
                }
            }
            NoteCardSurface {
                content(motion.scroll)
                    .background {
                        NoteCardDragSurface(drag: motion.drag, end: { motion.end() }, tap: motion.close, scroll: motion.scroll, menu: menu)
                    }
            }
            .offset(x: offset)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(scheme == .dark ? 0.30 : 0.15), radius: 15, x: 0, y: 7)
        .padding(.horizontal, 20)
        .onAppear {
            motion.cancel()
            motion.width = width; motion.draft = draft; motion.reduceMotion = reduceMotion
            motion.archive = archive; motion.dismiss = dismiss
        }
        .onChange(of: width) { _, value in motion.cancel(); motion.width = value }
        .onChange(of: reduceMotion) { _, value in motion.reduceMotion = value }
        .onDisappear { motion.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .pipitNotesHidden)) { _ in motion.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .pipitNoteSwipeBegan)) { notification in
            if let other = notification.object as? NoteSwipeMotion, other !== motion { motion.close() }
        }
    }
    private func trayButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension Notification.Name {
    static let pipitNotesHidden = Notification.Name("PipitNotesHidden")
    static let pipitNoteSwipeBegan = Notification.Name("PipitNoteSwipeBegan")
}
