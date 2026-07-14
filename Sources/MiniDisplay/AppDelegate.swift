import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let controller = DisplayController()
    private lazy var watcher = DisplayWatcher(controller: controller)
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()

        watcher.autoDisableEnabled = { Preferences.autoDisableEnabled }
        watcher.onStateChange = { [weak self] in self?.refreshMenu() }
        watcher.start()

        // Apply policy for the displays already attached at launch.
        watcher.evaluate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Always restore the built-in before quitting so the user is never left
        // with a disabled panel and no way to turn it back on.
        if !controller.isBuiltinActive() {
            controller.setBuiltin(enabled: true)
        }
        watcher.stop()
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "menubar.dock.rectangle",
                                   accessibilityDescription: "MiniDisplay")
        }
        refreshMenu()
    }

    private func refreshMenu() {
        let menu = NSMenu()

        let builtinActive = controller.isBuiltinActive()
        let hasExternal = controller.externalDisplaysPresent()

        let status = NSMenuItem(
            title: builtinActive ? "จอหลัก: ทำงานอยู่" : "จอหลัก: ดับอยู่",
            action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        menu.addItem(.separator())

        let auto = NSMenuItem(title: "ดับจอหลักอัตโนมัติเมื่อเสียบจอนอก",
                              action: #selector(toggleAuto), keyEquivalent: "")
        auto.target = self
        auto.state = Preferences.autoDisableEnabled ? .on : .off
        menu.addItem(auto)

        let manual = NSMenuItem(
            title: builtinActive ? "ดับจอหลักเดี๋ยวนี้" : "เปิดจอหลักเดี๋ยวนี้",
            action: #selector(toggleManual), keyEquivalent: "")
        manual.target = self
        // Disabling requires an external display; enabling is always allowed.
        manual.isEnabled = builtinActive ? hasExternal : true
        menu.addItem(manual)

        menu.addItem(.separator())

        let login = NSMenuItem(title: "เปิดเมื่อล็อกอิน",
                               action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "ออกจากโปรแกรม",
                              action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    // MARK: - Actions

    @objc private func toggleAuto() {
        Preferences.autoDisableEnabled.toggle()
        watcher.evaluate()
    }

    @objc private func toggleManual() {
        let makeActive = !controller.isBuiltinActive()
        controller.setBuiltin(enabled: makeActive)
        refreshMenu()
    }

    @objc private func toggleLogin() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
        refreshMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
