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
        // Restore every display we turned off, so the user is never left with a
        // disabled panel and no way to turn it back on.
        controller.restoreAll()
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

        let displays = controller.displays()
        let activeCount = displays.filter { $0.active }.count

        let header = NSMenuItem(title: "จอภาพ (คลิกเพื่อเปิด/ปิด)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        for d in displays {
            let item = NSMenuItem(title: "  \(d.name)",
                                  action: #selector(toggleDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.state = d.active ? .on : .off
            item.representedObject = NSNumber(value: d.id)
            // Can't turn off the last active display.
            item.isEnabled = !(d.active && activeCount <= 1)
            menu.addItem(item)
        }

        if displays.count > 1 {
            menu.addItem(.separator())

            let modeHeader = NSMenuItem(title: "เลือกโหมด", action: nil, keyEquivalent: "")
            modeHeader.isEnabled = false
            menu.addItem(modeHeader)

            let allTitle = displays.count == 2
                ? "  ใช้ทั้ง 2 จอพร้อมกัน"
                : "  เปิดทุกจอพร้อมกัน (\(displays.count) จอ)"
            let all = NSMenuItem(title: allTitle,
                                 action: #selector(useAllDisplays), keyEquivalent: "")
            all.target = self
            all.state = activeCount == displays.count ? .on : .off
            menu.addItem(all)

            for d in displays {
                let item = NSMenuItem(title: "  ใช้เฉพาะ\(d.name)",
                                      action: #selector(useOnlyDisplay(_:)), keyEquivalent: "")
                item.target = self
                item.state = (d.active && activeCount == 1) ? .on : .off
                item.representedObject = NSNumber(value: d.id)
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let auto = NSMenuItem(title: "ดับจอในตัวอัตโนมัติเมื่อเสียบจอนอก",
                              action: #selector(toggleAuto), keyEquivalent: "")
        auto.target = self
        auto.state = Preferences.autoDisableEnabled ? .on : .off
        menu.addItem(auto)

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

    @objc private func toggleDisplay(_ sender: NSMenuItem) {
        guard let num = sender.representedObject as? NSNumber else { return }
        let id = num.uint32Value as CGDirectDisplayID
        let makeActive = (sender.state == .off) // currently off -> enable
        watcher.noteManualChange()
        controller.setDisplay(id, enabled: makeActive)
        refreshMenu()
    }

    @objc private func useOnlyDisplay(_ sender: NSMenuItem) {
        guard let num = sender.representedObject as? NSNumber else { return }
        watcher.noteManualChange()
        controller.useOnly(num.uint32Value as CGDirectDisplayID)
        refreshMenu()
    }

    @objc private func useAllDisplays() {
        watcher.noteManualChange()
        controller.enableAll()
        refreshMenu()
    }

    @objc private func toggleAuto() {
        Preferences.autoDisableEnabled.toggle()
        watcher.evaluate()
    }

    @objc private func toggleLogin() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
        refreshMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
