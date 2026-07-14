import ServiceManagement
import os

/// Launch-at-login via SMAppService (macOS 13+). Registers the running .app
/// bundle as a login item.
enum LoginItem {
    private static let log = Logger(subsystem: "com.kxmonz.MiniDisplay", category: "loginitem")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns the new enabled state (best effort; logs on failure).
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return isEnabled
        } catch {
            log.error("login item \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
            return isEnabled
        }
    }
}
