import AppKit
import CoreGraphics
import os

/// Owns enable/disable of every attached display. All configuration changes go
/// through here so the failsafe (never turn off the last active display) is
/// enforced in one place, and so disabled displays — which drop out of
/// CGGetOnlineDisplayList on Apple Silicon — stay known and re-enable-able.
final class DisplayController {

    static let log = Logger(subsystem: "com.kxmonz.MiniDisplay", category: "display")

    struct Info {
        let id: CGDirectDisplayID
        let isBuiltin: Bool
        let name: String
        let active: Bool
    }

    /// Human-readable names captured while a display is online (they are absent
    /// once it is disabled).
    private var nameCache: [CGDirectDisplayID: String] = [:]
    private var builtinCache: [CGDirectDisplayID: Bool] = [:]

    /// Last-known built-in ID, retained across disable so it can be turned back
    /// on (a disabled display is no longer enumerable via the online list).
    private(set) var cachedBuiltinID: CGDirectDisplayID?

    /// Displays we turned off. Kept so they still appear in the menu (offline)
    /// and can be re-enabled by their cached ID. Mirrored to UserDefaults so the
    /// set survives a crash — see `Preferences.disabledDisplayIDs`.
    private var manuallyDisabled: Set<CGDirectDisplayID> = [] {
        didSet {
            guard manuallyDisabled != oldValue else { return }
            Preferences.disabledDisplayIDs = manuallyDisabled.sorted()
        }
    }

    /// Displays that could not be turned back on — unplugged while disabled, so
    /// there is nothing left to restore. Tracked so we don't wait on them.
    private var unreachableDisplays: Set<CGDirectDisplayID> = []

    /// Adopts displays a previous run left disabled. Without this they would be
    /// invisible to us — absent from the online list, absent from the menu, and
    /// impossible to re-enable short of a reboot.
    init() {
        let online = Set(onlineDisplays())
        let stranded = Preferences.disabledDisplayIDs.filter { id in
            !online.contains(id) && displayExists(id)
        }
        manuallyDisabled = Set(stranded)
        for id in stranded where CGDisplayIsBuiltin(id) != 0 {
            builtinCache[id] = true
            cachedBuiltinID = id
        }
        if !stranded.isEmpty {
            Self.log.info("adopted \(stranded.count) display(s) left disabled by a previous run")
        }
        // Drop IDs that no longer resolve (display unplugged, or IDs reshuffled
        // by a reboot) so stale entries can't accumulate.
        Preferences.disabledDisplayIDs = manuallyDisabled.sorted()
    }

    // MARK: - Queries

    /// Every display we know about: currently online plus any we disabled.
    /// Built-in first, then by ID.
    func displays() -> [Info] {
        refreshCaches()
        let online = Set(onlineDisplays())
        let ids = online.union(manuallyDisabled)
        return ids.map { id -> Info in
            let builtin = builtinCache[id] ?? (CGDisplayIsBuiltin(id) != 0)
            let name = builtin ? "จอในตัว" : (nameCache[id] ?? "จอนอก")
            let active = online.contains(id) && CGDisplayIsActive(id) != 0
            return Info(id: id, isBuiltin: builtin, name: name, active: active)
        }
        .sorted { a, b in a.isBuiltin != b.isBuiltin ? a.isBuiltin : a.id < b.id }
    }

    func builtinDisplayID() -> CGDirectDisplayID? {
        for id in onlineDisplays() where CGDisplayIsBuiltin(id) != 0 {
            cachedBuiltinID = id
            return id
        }
        return nil
    }

    /// Count of online, active, non-built-in displays.
    func externalActiveCount() -> Int {
        onlineDisplays().filter { CGDisplayIsBuiltin($0) == 0 && CGDisplayIsActive($0) != 0 }.count
    }

    /// Count of all online, active displays.
    func activeCount() -> Int {
        onlineDisplays().filter { CGDisplayIsActive($0) != 0 }.count
    }

    func isActive(_ id: CGDirectDisplayID) -> Bool {
        Set(onlineDisplays()).contains(id) && CGDisplayIsActive(id) != 0
    }

    // MARK: - Mutation

    /// Enable or disable a specific display. Failsafe: refuses to turn off the
    /// last remaining active display so we can never black out every screen.
    @discardableResult
    func setDisplay(_ id: CGDirectDisplayID, enabled: Bool) -> Bool {
        if !enabled && activeCount() <= 1 {
            Self.log.error("refusing to disable the last active display")
            return false
        }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            Self.log.error("CGBeginDisplayConfiguration failed")
            return false
        }

        let err = CGSConfigureDisplayEnabled(config, id, enabled)
        if err != .success {
            Self.log.error("CGSConfigureDisplayEnabled failed: \(err.rawValue)")
            CGCancelDisplayConfiguration(config)
            return false
        }

        let done = CGCompleteDisplayConfiguration(config, .forSession)
        if done != .success {
            Self.log.error("CGCompleteDisplayConfiguration failed: \(done.rawValue)")
            return false
        }

        if enabled { manuallyDisabled.remove(id) } else { manuallyDisabled.insert(id) }
        Self.log.info("display \(id) \(enabled ? "enabled" : "disabled")")
        return true
    }

    /// Apply on/off states to several displays in one configuration transaction,
    /// so switching between displays never leaves an intermediate all-black step.
    /// Displays not mentioned in `targets` keep their current state. Failsafe:
    /// refuses any request that would leave nothing active.
    @discardableResult
    func apply(_ targets: [CGDirectDisplayID: Bool]) -> Bool {
        let online = Set(onlineDisplays())
        var desired: [CGDirectDisplayID: Bool] = [:]
        for id in online.union(manuallyDisabled) {
            desired[id] = targets[id] ?? (online.contains(id) && CGDisplayIsActive(id) != 0)
        }

        guard desired.values.contains(true) else {
            Self.log.error("refusing to disable every display")
            return false
        }

        let changes = desired.filter { id, enabled in
            enabled != (online.contains(id) && CGDisplayIsActive(id) != 0)
        }
        guard !changes.isEmpty else { return true }

        if configure(changes) {
            for (id, enabled) in changes { note(id, enabled: enabled) }
            return true
        }

        // The batch was rejected as a whole and CoreGraphics won't say which
        // display it choked on — a display unplugged while disabled fails only
        // at CGCompleteDisplayConfiguration. Fall back to one transaction per
        // display so a single dead display can't keep the others dark. Enables
        // run first, so the screen count never dips on the way through.
        Self.log.error("batch reconfiguration failed; falling back to per-display")
        guard changes.count > 1 else { return false }

        var madeChange = false
        for (id, _) in changes.filter({ $0.value }) {
            if configure([id: true]) {
                note(id, enabled: true)
                madeChange = true
            } else {
                Self.log.error("display \(id) cannot be enabled; assuming it is gone")
                manuallyDisabled.remove(id)
                unreachableDisplays.insert(id)
            }
        }
        for (id, _) in changes.filter({ !$0.value }) {
            madeChange = setDisplay(id, enabled: false) || madeChange
        }
        return madeChange
    }

    /// One all-or-nothing display-configuration transaction.
    private func configure(_ changes: [CGDirectDisplayID: Bool]) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            Self.log.error("CGBeginDisplayConfiguration failed")
            return false
        }
        for (id, enabled) in changes {
            let err = CGSConfigureDisplayEnabled(config, id, enabled)
            if err != .success {
                Self.log.error("CGSConfigureDisplayEnabled(\(id), \(enabled)) failed: \(err.rawValue)")
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        if done != .success {
            Self.log.error("CGCompleteDisplayConfiguration failed: \(done.rawValue)")
            return false
        }
        return true
    }

    private func note(_ id: CGDirectDisplayID, enabled: Bool) {
        if enabled { manuallyDisabled.remove(id) } else { manuallyDisabled.insert(id) }
        Self.log.info("display \(id) \(enabled ? "enabled" : "disabled")")
    }

    /// Use exactly one display: turn it on and turn every other one off.
    @discardableResult
    func useOnly(_ id: CGDirectDisplayID) -> Bool {
        var targets: [CGDirectDisplayID: Bool] = [:]
        for info in displays() { targets[info.id] = (info.id == id) }
        return apply(targets)
    }

    /// Turn on every display we know about.
    @discardableResult
    func enableAll() -> Bool {
        var targets: [CGDirectDisplayID: Bool] = [:]
        for info in displays() { targets[info.id] = true }
        return apply(targets)
    }

    /// Re-enable everything we turned off (used before quitting).
    ///
    /// Blocks until the displays actually come back, because a display
    /// reconfiguration is asynchronous: on quit the process would otherwise exit
    /// before the change lands and the display would stay dark, with no live
    /// instance left that knows it exists.
    func restoreAll(waitingUpTo timeout: TimeInterval = 5) {
        let ids = manuallyDisabled
        guard !ids.isEmpty else { return }

        apply(Dictionary(uniqueKeysWithValues: ids.map { ($0, true) }))

        // Anything apply() gave up on is gone for good — don't wait on it.
        let expected = ids.subtracting(unreachableDisplays)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if expected.allSatisfy({ isActive($0) }) {
                Self.log.info("restored \(expected.count) display(s)")
                return
            }
            usleep(100_000)
        }
        Self.log.error("timed out waiting for \(expected.count) display(s) to come back")
    }

    // MARK: - Private

    /// Whether a display ID refers to a real panel. Disabled displays still
    /// answer these queries; made-up IDs report 0xFFFFFFFF for both.
    private func displayExists(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayVendorNumber(id) != 0xFFFF_FFFF && CGDisplayModelNumber(id) != 0xFFFF_FFFF
    }

    private func refreshCaches() {
        for id in onlineDisplays() {
            let builtin = CGDisplayIsBuiltin(id) != 0
            builtinCache[id] = builtin
            if builtin { cachedBuiltinID = id }
            if let name = screenName(for: id) { nameCache[id] = name }
        }
    }

    private func screenName(for id: CGDirectDisplayID) -> String? {
        for screen in NSScreen.screens {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            if let num = screen.deviceDescription[key] as? NSNumber, num.uint32Value == id {
                let name = screen.localizedName
                return name.isEmpty ? nil : name
            }
        }
        return nil
    }

    private func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }
}
