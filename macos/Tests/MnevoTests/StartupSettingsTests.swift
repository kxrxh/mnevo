import AppKit
import XCTest

@testable import Mnevo

final class StartupSettingsTests: AppKitTestCase {
    func testHiddenIconCanRecoverThroughReopen() throws {
        let controller = AppDelegate()
        controller.setupWindow()
        controller.setupMenu()
        defer {
            controller.settingsWindow?.close()
            controller.panel.close()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        let candidate = try JSONDecoder().decode(
            AppSettings.self, from: Data("{\"showMenuBarIcon\":false,\"openShortcut\":null}".utf8))
        guard controller.applySettings(candidate) == nil else {
            throw MnevoError(message: "Hidden menu-bar settings were rejected")
        }
        var failures: [String] = []
        if controller.statusItem.isVisible {
            failures.append("Menu-bar visibility did not apply to the running status item")
        }
        let delegate: NSApplicationDelegate = controller
        let result = delegate.applicationShouldHandleReopen?(
            NSApplication.shared, hasVisibleWindows: false)
        if result != false || controller.settingsWindow?.window?.isVisible != true {
            failures.append("Reopening Mnevo without its icon or hotkey did not open Settings")
        }
        let restored = try JSONDecoder().decode(
            AppSettings.self, from: Data("{\"showMenuBarIcon\":true,\"openShortcut\":null}".utf8))
        _ = controller.applySettings(restored)
        if !controller.statusItem.isVisible {
            failures.append("Re-enabling the menu-bar icon did not restore it")
        }
        if !failures.isEmpty { throw MnevoError(message: failures.joined(separator: "; ")) }
    }
}
