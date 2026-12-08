import AppKit
import Carbon

struct KeyBinding: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var label: String
    static let capture = KeyBinding(key: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey), label: "⇧⌘2")
    static let notes = KeyBinding(key: UInt32(kVK_ANSI_1), modifiers: UInt32(cmdKey | shiftKey), label: "⇧⌘1")
    static let blackout = KeyBinding(key: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | cmdKey), label: "⌃⌘B")
}

enum HotkeyAction: UInt32, CaseIterable {
    case notes = 1, capture = 2, blackout = 3

    var defaultBinding: KeyBinding {
        switch self {
        case .notes: return .notes
        case .capture: return .capture
        case .blackout: return .blackout
        }
    }
}

@MainActor final class Hotkeys {
    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    var action: ((UInt32) -> Void)?
    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                          nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr else { return status }
            let owner = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { owner.action?(id.id) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    deinit {
        references.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
    func binding(_ id: UInt32) -> KeyBinding {
        if let data = UserDefaults.standard.data(forKey: "hotkey.\(id)"),
           let binding = try? JSONDecoder().decode(KeyBinding.self, from: data) { return binding }
        return HotkeyAction(rawValue: id)?.defaultBinding ?? .capture
    }
    func register() throws {
        references.forEach { UnregisterEventHotKey($0) }; references = []
        for action in HotkeyAction.allCases {
            let id = action.rawValue
            let binding = binding(id)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(binding.key, binding.modifiers,
                                            EventHotKeyID(signature: 0x50697074, id: id),
                                            GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else {
                throw NSError(domain: "Pipit", code: Int(status), userInfo: [NSLocalizedDescriptionKey:
                    "Shortcut \(binding.label) is unavailable. Choose another in Settings."])
            }
            references.append(ref)
        }
    }
    func set(_ value: KeyBinding, id: UInt32) throws {
        guard !(value.key == UInt32(kVK_ANSI_Comma) && value.modifiers == UInt32(cmdKey)) else {
            throw NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey: "⌘, is reserved for Settings. Choose another shortcut."])
        }
        guard !HotkeyAction.allCases.contains(where: { action in
            let other = binding(action.rawValue)
            return action.rawValue != id && value.key == other.key && value.modifiers == other.modifiers
        }) else {
            throw NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose different shortcuts for notes, OCR, and blackout."])
        }
        let old = binding(id)
        UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: "hotkey.\(id)")
        do { try register() }
        catch {
            UserDefaults.standard.set(try? JSONEncoder().encode(old), forKey: "hotkey.\(id)")
            try? register(); throw error
        }
    }
}

final class ShortcutButton: NSButton {
    var onRecord: ((KeyBinding) -> Void)?
    private var recording = false
    private var oldTitle = ""
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        oldTitle = title; recording = true; title = "Press shortcut…"; window?.makeFirstResponder(self)
    }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted && recording { recording = false; title = oldTitle }
        return accepted
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event); return true
    }
    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        if event.keyCode == UInt16(kVK_Escape) { recording = false; title = oldTitle; return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else { NSSound.beep(); return }
        var modifiers: UInt32 = 0
        var label = ""
        for (flag, mask, symbol): (NSEvent.ModifierFlags, Int, String) in [
            (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
        ] { if flags.contains(flag) { modifiers |= UInt32(mask); label += symbol } }
        label += event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
        recording = false; title = oldTitle
        onRecord?(KeyBinding(key: UInt32(event.keyCode), modifiers: modifiers, label: label))
    }
}
