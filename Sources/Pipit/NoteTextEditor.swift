import AppKit
import SwiftUI

/// A native plain-text field that keeps selection and undo intact across autosaves.
struct NoteTextEditor: NSViewRepresentable {
    /// Measure using the same font, wrapping, and zero padding as the native editor.
    static func contentHeight(_ text: String, fontSize: CGFloat, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(string: text, attributes: [.font: NSFont.systemFont(ofSize: fontSize)])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY))
    }

    @Binding var text: String
    let noteID: UUID
    let fontSize: CGFloat
    var placeholder: String = ""
    var focusRequest: UUID?
    var scrollsStack = false
    var onHorizontalScroll: ((NSEvent) -> Void)?
    let onBeginEditing: () -> Void
    let onEndEditing: () -> Void
    let onSubmit: () -> Void
    var onDismiss: (() -> Void)?
    var onCopy: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NoteEditorScrollView {
        let scroll = NoteEditorScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none
        let view = NoteEditorTextView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.isRichText = false
        view.isEditable = true
        view.isSelectable = true
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.delegate = context.coordinator
        scroll.documentView = view
        updateNSView(scroll, context: context)
        return scroll
    }
    func updateNSView(_ scroll: NoteEditorScrollView, context: Context) {
        guard let view = scroll.documentView as? NoteEditorTextView else { return }
        let coordinator = context.coordinator
        coordinator.owner = self
        scroll.scrollsStack = scrollsStack
        scroll.onHorizontalScroll = onHorizontalScroll
        if view.font?.pointSize != fontSize { view.font = .systemFont(ofSize: fontSize) }
        view.textColor = .labelColor
        view.insertionPointColor = .labelColor
        view.placeholder = placeholder
        view.setAccessibilityLabel(placeholder.isEmpty ? "Saved note" : "Write a note")
        coordinator.synchronizing = true
        view.synchronize(text: text, noteID: noteID)
        coordinator.synchronizing = false
        view.onBeginEditing = onBeginEditing
        view.onEndEditing = onEndEditing
        view.onSubmit = onSubmit
        view.onDismiss = onDismiss
        view.onCopy = onCopy
        if let token = focusRequest, coordinator.appliedFocus != token {
            DispatchQueue.main.async { [weak view, weak coordinator] in
                guard let view, let coordinator, coordinator.owner.focusRequest == token,
                      let window = view.window, window.isVisible else { return }
                if window.makeFirstResponder(view) { coordinator.appliedFocus = token }
            }
        }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var owner: NoteTextEditor
        var appliedFocus: UUID?
        var synchronizing = false
        init(_ owner: NoteTextEditor) { self.owner = owner }
        func textDidChange(_ notification: Notification) {
            guard !synchronizing, let view = notification.object as? NSTextView,
                  owner.text != view.string else { return }
            owner.text = view.string
        }
    }
}

final class NoteEditorScrollView: NSScrollView {
    var scrollsStack = false
    var onHorizontalScroll: ((NSEvent) -> Void)?
    private let horizontalRouter = NoteHorizontalScrollRouter()
    override func scrollWheel(with event: NSEvent) {
        if horizontalRouter.route(event, to: onHorizontalScroll) { return }
        if scrollsStack && !event.modifierFlags.contains(.option) {
            nextResponder?.scrollWheel(with: event)
        } else { super.scrollWheel(with: event) }
    }
}

final class NoteEditorTextView: NSTextView {
    // AppKit otherwise shares the window's undo stack across all note editors.
    private let noteUndoManager = UndoManager()
    override var undoManager: UndoManager? { noteUndoManager }
    var onBeginEditing: (() -> Void)?
    var onEndEditing: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onCopy: (() -> Void)?
    var placeholder = "" { didSet { needsDisplay = true } }
    private var noteID: UUID?

    func synchronize(text: String, noteID: UUID) {
        if self.noteID != noteID {
            self.noteID = noteID
            string = text
            setSelectedRange(NSRange(location: 0, length: 0))
            undoManager?.removeAllActions()
        } else if string != text {
            let selection = selectedRange()
            string = text
            let count = (text as NSString).length
            let location = min(selection.location, count)
            setSelectedRange(NSRange(location: location, length: min(selection.length, count - location)))
        }
        needsDisplay = true
    }
    override func copy(_ sender: Any?) {
        let hasSelection = selectedRange().length > 0
        super.copy(sender)
        if hasSelection { onCopy?() }
    }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onBeginEditing?() }
        return accepted
    }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onEndEditing?() }
        return accepted
    }
    private func isSubmit(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return modifiers == .command && (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText()
    }
    private func handleCommand(_ event: NSEvent) -> Bool {
        if isSubmit(event) { onSubmit?(); return true }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        // Menu-bar apps may have no main Edit menu. Keep standard shortcuts local.
        if modifiers == .command {
            switch key {
            case "a": selectAll(nil)
            case "c": copy(nil)
            case "x": cut(nil)
            case "v": paste(nil)
            case "z": if undoManager?.canUndo == true { undoManager?.undo() }
            default: return false
            }
            return true
        }
        if modifiers == [.command, .shift], key == "z" {
            if undoManager?.canRedo == true { undoManager?.redo() }
            return true
        }
        return false
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, handleCommand(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && !hasMarkedText(), let onDismiss { onDismiss(); return }
        if handleCommand(event) { return }
        super.keyDown(with: event)
    }
    override func cancelOperation(_ sender: Any?) {
        if !hasMarkedText(), let onDismiss { onDismiss() }
        else { super.cancelOperation(sender) }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholder.isEmpty && !hasMarkedText() {
            (placeholder as NSString).draw(at: .zero, withAttributes: [
                .font: font ?? NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.placeholderTextColor
            ])
        }
    }
}
