import AppKit
import CoreGraphics

struct BlackoutDisplay: Equatable {
    let id: CGDirectDisplayID
    let identity: String
    let builtIn: Bool
    let mirrorRoot: CGDirectDisplayID?
}

struct DisplayGamma: Equatable {
    let red: [CGGammaValue]
    let green: [CGGammaValue]
    let blue: [CGGammaValue]

    static func black(count: Int) -> DisplayGamma {
        let zero = [CGGammaValue](repeating: 0, count: count)
        return DisplayGamma(red: zero, green: zero, blue: zero)
    }
}

@MainActor protocol DisplayBlackoutBackend {
    func displays() throws -> [BlackoutDisplay]
    func gamma(for id: CGDirectDisplayID) throws -> DisplayGamma
    func setGamma(_ gamma: DisplayGamma, for id: CGDirectDisplayID) throws
}

@MainActor struct CoreGraphicsBlackoutBackend: DisplayBlackoutBackend {
    func displays() throws -> [BlackoutDisplay] {
        var count: UInt32 = 0
        try check(CGGetOnlineDisplayList(0, nil, &count))
        guard count > 0 else { throw failure("Could not access the connected displays. Try again.") }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        try check(CGGetOnlineDisplayList(count, &ids, &count))
        guard count > 0 else { throw failure("The display configuration is changing. Try again.") }
        return try ids.prefix(Int(count)).map { id in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
                throw failure("Could not identify a connected display.")
            }
            let root = CGDisplayMirrorsDisplay(id)
            return BlackoutDisplay(id: id, identity: CFUUIDCreateString(nil, uuid) as String,
                builtIn: CGDisplayIsBuiltin(id) != 0,
                mirrorRoot: CGDisplayIsInMirrorSet(id) != 0 ? (root == kCGNullDirectDisplay ? id : root) : nil)
        }
    }

    func gamma(for id: CGDirectDisplayID) throws -> DisplayGamma {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 0, capacity <= 65536 else {
            throw failure("This external display does not support software blackout.")
        }
        var red = [CGGammaValue](repeating: 0, count: Int(capacity))
        var green = red, blue = red
        var count: UInt32 = 0
        try check(CGGetDisplayTransferByTable(id, capacity, &red, &green, &blue, &count))
        guard count > 0, count <= capacity else { throw failure("Could not save the display’s color output.") }
        return DisplayGamma(red: Array(red.prefix(Int(count))), green: Array(green.prefix(Int(count))),
                            blue: Array(blue.prefix(Int(count))))
    }

    func setGamma(_ gamma: DisplayGamma, for id: CGDirectDisplayID) throws {
        try check(CGSetDisplayTransferByTable(id, UInt32(gamma.red.count), gamma.red, gamma.green, gamma.blue))
    }

    private func check(_ error: CGError) throws {
        guard error == .success else { throw failure("Display control failed (\(error.rawValue)).") }
    }
    private func failure(_ message: String) -> NSError {
        NSError(domain: "Pipit.DisplayBlackout", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// Owns only the external outputs in the built-in display's mirror group.
/// Gamma snapshots stay in memory and are never replaced with black snapshots on wake.
@MainActor final class DisplayBlackout {
    private struct Saved {
        let identity: String
        let gamma: DisplayGamma
    }
    private let backend: any DisplayBlackoutBackend
    private var saved: [Saved] = []
    private var sleeping = false
    private var observing = false
    var onChange: (() -> Void)?
    var onError: ((String) -> Void)?

    init(backend: any DisplayBlackoutBackend) { self.backend = backend }
    convenience init() { self.init(backend: CoreGraphicsBlackoutBackend()) }

    var isActive: Bool { !saved.isEmpty }
    var canToggle: Bool { isActive || ((try? targets(in: backend.displays()).isEmpty) == false) }

    private func targets(in displays: [BlackoutDisplay]) -> [BlackoutDisplay] {
        let roots = Set(displays.filter(\.builtIn).compactMap(\.mirrorRoot))
        return displays.filter { !$0.builtIn && $0.mirrorRoot.map { roots.contains($0) } == true }
    }

    func toggle() throws {
        if isActive { try restore(); return }
        let targets = targets(in: try backend.displays())
        guard !targets.isEmpty else {
            throw NSError(domain: "Pipit.DisplayBlackout", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "Connect an external display and mirror your built-in screen to use blackout."])
        }
        // Read every original before changing any output.
        let snapshots = try targets.map { Saved(identity: $0.identity, gamma: try backend.gamma(for: $0.id)) }
        do {
            for (display, snapshot) in zip(targets, snapshots) {
                saved.append(snapshot) // A failing write may still have changed the hardware.
                try backend.setGamma(.black(count: snapshot.gamma.red.count), for: display.id)
            }
            onChange?()
        } catch {
            let activationError = error
            do { try restore() }
            catch {
                throw NSError(domain: "Pipit.DisplayBlackout", code: 3, userInfo: [NSLocalizedDescriptionKey:
                    "Blackout failed and some displays could not be restored. Choose Restore External Displays to retry. \(error.localizedDescription)"])
            }
            throw activationError
        }
    }

    func restore() throws {
        guard isActive else { return }
        defer { onChange?() }
        let displays = try backend.displays()
        var remaining: [Saved] = []
        var failure: Error?
        for snapshot in saved {
            guard let display = displays.first(where: { $0.identity == snapshot.identity && !$0.builtIn }) else { continue }
            do { try backend.setGamma(snapshot.gamma, for: display.id) }
            catch { remaining.append(snapshot); failure = error }
        }
        saved = remaining
        if let failure { throw failure }
    }

    func reconcile() throws {
        guard isActive, !sleeping else { return }
        let displays = try backend.displays()
        let eligible = Set(targets(in: displays).map(\.identity))
        var remaining: [Saved] = []
        var failure: Error?
        for snapshot in saved {
            guard let display = displays.first(where: { $0.identity == snapshot.identity && !$0.builtIn }) else { continue }
            let keepBlack = eligible.contains(snapshot.identity)
            do {
                try backend.setGamma(keepBlack ? .black(count: snapshot.gamma.red.count) : snapshot.gamma, for: display.id)
                if keepBlack { remaining.append(snapshot) }
            } catch { remaining.append(snapshot); failure = error }
        }
        saved = remaining
        onChange?()
        if let failure { throw failure }
    }

    func startObserving() {
        guard !observing else { return }; observing = true
        NotificationCenter.default.addObserver(self, selector: #selector(configurationChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(willSleep), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(didWake), name: name, object: nil)
        }
    }

    @objc private func willSleep() { sleeping = true }
    @objc private func didWake() { sleeping = false; configurationChanged() }
    @objc private func configurationChanged() {
        do { try reconcile(); onChange?() }
        catch { onError?(error.localizedDescription) }
    }
    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
