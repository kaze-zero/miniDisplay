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
    /// and can be re-enabled by their cached ID.
    private var manuallyDisabled: Set<CGDirectDisplayID> = []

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

    /// Re-enable everything we turned off (used before quitting).
    func restoreAll() {
        for id in manuallyDisabled { setDisplay(id, enabled: true) }
    }

    // MARK: - Private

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
