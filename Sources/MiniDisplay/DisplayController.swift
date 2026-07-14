import CoreGraphics
import os

/// Owns the enable/disable state of the built-in display. All configuration
/// changes go through here so the failsafe (never leave zero active screens)
/// is enforced in one place.
final class DisplayController {

    static let log = Logger(subsystem: "com.kxmonz.MiniDisplay", category: "display")

    /// Last-known built-in display ID. Once the built-in is disabled it drops
    /// out of CGGetOnlineDisplayList entirely (Apple Silicon), so we must reuse
    /// this cached ID to turn it back on — re-querying the online list would
    /// return nil and the panel could never be re-enabled programmatically.
    private var cachedBuiltinID: CGDirectDisplayID?

    /// The current display ID of the built-in panel while it is online, or nil.
    /// Caches the ID as a side effect so it survives the display being disabled.
    func builtinDisplayID() -> CGDirectDisplayID? {
        for id in onlineDisplays() where CGDisplayIsBuiltin(id) != 0 {
            cachedBuiltinID = id
            return id
        }
        return nil
    }

    /// True when at least one non-built-in display is online (a real external
    /// monitor we can fall back to before disabling the built-in).
    func externalDisplaysPresent() -> Bool {
        onlineDisplays().contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// Whether the built-in panel is currently powered/active in the arrangement.
    func isBuiltinActive() -> Bool {
        guard let id = builtinDisplayID() else { return false }
        return CGDisplayIsActive(id) != 0
    }

    /// Enable or disable the built-in display inside a single configuration
    /// transaction held for the whole login session.
    ///
    /// Failsafe: refuses to disable if no external display is online, so we can
    /// never black out every screen.
    @discardableResult
    func setBuiltin(enabled: Bool) -> Bool {
        // When enabling, the panel is disabled and absent from the online list,
        // so fall back to the cached ID captured before it was turned off.
        guard let builtin = builtinDisplayID() ?? (enabled ? cachedBuiltinID : nil) else {
            Self.log.error("no built-in display found")
            return false
        }

        if !enabled && !externalDisplaysPresent() {
            Self.log.error("refusing to disable built-in: no external display online")
            return false
        }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            Self.log.error("CGBeginDisplayConfiguration failed")
            return false
        }

        let err = CGSConfigureDisplayEnabled(config, builtin, enabled)
        if err != .success {
            Self.log.error("CGSConfigureDisplayEnabled failed: \(err.rawValue)")
            CGCancelDisplayConfiguration(config)
            return false
        }

        let complete = CGCompleteDisplayConfiguration(config, .forSession)
        if complete != .success {
            Self.log.error("CGCompleteDisplayConfiguration failed: \(complete.rawValue)")
            return false
        }

        Self.log.info("built-in display \(enabled ? "enabled" : "disabled")")
        return true
    }

    // MARK: - Private

    private func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }
}
