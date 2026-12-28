import AppKit
import XCTest

@testable import Mnevo

final class UpdateWindowTests: AppKitTestCase {
    func testLocalBuildExplainsSigningBeforeInstallingAnUpdate() throws {
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent(
            "\(UUID().uuidString).app")
        let contents = bundle.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["MnevoLocalSigning": true], format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let updater = AppUpdater(
            bundleURL: bundle, running: UpdateVersion(number: "0.3.2", build: 5))
        let controller = UpdateWindowController(updater: updater) { XCTFail("Unexpected restart") }
        defer { controller.close() }
        controller.render(.available(MnevoRelease(version: "0.3.3")))
        XCTAssertTrue(controller.message.stringValue.contains("Apple Development"))
        XCTAssertEqual(controller.primaryButton.title, "Sign & Update")
        XCTAssertTrue(controller.primaryButton.isEnabled)
        controller.render(.current)
        XCTAssertFalse(controller.primaryButton.isHidden)
    }

    func testUpdateStatesExposeTheirActionsAndKeepControlsInsideTheWindow() throws {
        let updater = AppUpdater(
            bundleURL: URL(fileURLWithPath: "/tmp/Mnevo-update-window-test.app"),
            running: UpdateVersion(number: "0.3.2", build: 5))
        var restarted = false
        let controller = UpdateWindowController(updater: updater) { restarted = true }
        defer { controller.close() }
        for (state, title, enabled) in [
            (UpdateWindowController.State.checking, "Checking…", false),
            (.current, "Check Again", true),
            (.available(MnevoRelease(version: "0.3.3")), "Update Mnevo", true),
            (.installing, "Installing…", false),
            (.failed("No internet connection. Try again when you’re online."), "Try Again", true),
            (.ready(UpdateVersion(number: "0.3.3", build: 6)), "Restart Mnevo", true),
        ] {
            controller.render(state)
            if case .available = state {
                XCTAssertTrue(controller.message.stringValue.contains("GitHub"))
            }
            XCTAssertEqual(controller.primaryButton.title, title)
            XCTAssertEqual(controller.primaryButton.isEnabled, enabled)
            let content = try XCTUnwrap(controller.window?.contentView)
            content.layoutSubtreeIfNeeded()
            for view in [controller.primaryButton, controller.message, controller.heading] {
                XCTAssertTrue(
                    content.bounds.insetBy(dx: -1, dy: -1).contains(
                        view.convert(view.bounds, to: content)))
            }
        }
        controller.primaryButton.performClick(nil)
        XCTAssertTrue(restarted)
        XCTAssertFalse(controller.primaryButton.isEnabled)
    }

    func testUpdateActionIsPresentInBothHistoryMenus() throws {
        let controller = AppDelegate()
        controller.setupMenu()
        defer { NSStatusBar.system.removeStatusItem(controller.statusItem) }
        let options = controller.makeOptionsMenu()
        let help = try XCTUnwrap(options.item(withTitle: "Help & Updates")?.submenu)
        XCTAssertNotNil(help.item(withTitle: "Quick Guide"))
        XCTAssertNotNil(help.item(withTitle: "About Mnevo"))
        for menu in [help, controller.statusMenu] {
            let item = try XCTUnwrap(
                menu.items.first { $0.action == #selector(AppDelegate.checkForUpdates(_:)) })
            XCTAssertEqual(item.title, "Check for Updates")
            XCTAssertTrue(item.target === controller)
        }
    }
}
