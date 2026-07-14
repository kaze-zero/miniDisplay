import CoreGraphics
import Foundation

/// Thin wrapper over UserDefaults for the app's persisted state.
enum Preferences {
    private static let autoDisableKey = "autoDisableEnabled"
    private static let disabledDisplaysKey = "disabledDisplayIDs"

    /// IDs of displays we turned off, persisted so a crash (or any exit that
    /// skips the restore) can't strand a display: once disabled it vanishes from
    /// CGGetOnlineDisplayList on Apple Silicon, so a fresh process has no other
    /// way to learn it exists — and therefore no way to turn it back on.
    static var disabledDisplayIDs: [CGDirectDisplayID] {
        get {
            let raw = UserDefaults.standard.array(forKey: disabledDisplaysKey) as? [NSNumber] ?? []
            return raw.map { $0.uint32Value }
        }
        set {
            let raw = newValue.map { NSNumber(value: $0) }
            UserDefaults.standard.set(raw, forKey: disabledDisplaysKey)
        }
    }

    static var autoDisableEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: autoDisableKey) == nil {
                return true // default on
            }
            return UserDefaults.standard.bool(forKey: autoDisableKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoDisableKey)
        }
    }
}
