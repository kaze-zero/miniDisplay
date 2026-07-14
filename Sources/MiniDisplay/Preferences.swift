import Foundation

/// Thin wrapper over UserDefaults for the app's two persisted preferences.
enum Preferences {
    private static let autoDisableKey = "autoDisableEnabled"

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
