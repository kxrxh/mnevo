import AppKit
import XCTest

@testable import Mnevo

final class UpdateWindowTests: AppKitTestCase {
    private func captureWindowSnapshotsIfRequested() throws {
        guard let directory = ProcessInfo.processInfo.environment["MNEVO_UI_SNAPSHOT_DIR"] else {
            return
        }
        let sourceIcon = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Mnevo.icns")
        let bundle = URL(fileURLWithPath: directory).appendingPathComponent("Mnevo.app")
        let resources = bundle.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data(contentsOf: sourceIcon).write(to: resources.appendingPathComponent("Mnevo.icns"))
        defer { try? FileManager.default.removeItem(at: bundle) }
        let updater = AppUpdater(
            bundleURL: bundle,
            running: UpdateVersion(number: "0.3.2", build: 5))
        let controller = UpdateWindowController(updater: updater) {}
        defer { controller.close() }
        let states: [(String, UpdateWindowController.State)] = [
            ("available", .available(MnevoRelease(version: "0.3.3"))),
            ("restart", .ready(UpdateVersion(number: "0.3.3", build: 6))),
            (
                "error",
                .failed(
                    "Couldn’t download the installer from GitHub. Try again later."
                )
            ),
            ("installing", .installing),
        ]
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true)
        for (theme, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            controller.window?.appearance = NSAppearance(named: name)
            for (stateName, state) in states {
                controller.render(state)
                controller.showWindow(nil)
                controller.window?.makeKeyAndOrderFront(nil)
                controller.window?.displayIfNeeded()
                _ = pump(until: { false }, timeout: 0.1)
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = [
                    "-x", "-l\(try XCTUnwrap(controller.window).windowNumber)",
                    URL(fileURLWithPath: directory).appendingPathComponent(
                        "\(stateName)-\(theme).png"
                    ).path,
                ]
                try capture.run()
                capture.waitUntilExit()
                XCTAssertEqual(capture.terminationStatus, 0)
            }
        }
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
        try captureWindowSnapshotsIfRequested()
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
            XCTAssertEqual(item.title, "Check for Updates…")
            XCTAssertTrue(item.target === controller)
        }
    }
}
