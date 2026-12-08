import AppKit
import XCTest

@testable import Mnevo

final class ColorPanelMemoryTests: AppKitTestCase {
    func testClosingUntouchedSettingsDoesNotCreateColorPanel() throws {
        guard !NSColorPanel.sharedColorPanelExists else {
            throw XCTSkip("A previous test already initialized the shared color panel")
        }
        let controller = SettingsWindowController(settings: AppSettings()) { _ in nil }
        defer { controller.close() }
        controller.showWindow(nil)
        try require(!NSColorPanel.sharedColorPanelExists, "Settings created an unused color panel")
        try require(controller.colorWells.values.allSatisfy { !$0.isActive })
        controller.close()
        try require(
            !NSColorPanel.sharedColorPanelExists,
            "Closing inactive color wells initialized the shared color panel")
    }

    func testClosingUsedSettingsDeactivatesItsColorWell() throws {
        let controller = SettingsWindowController(settings: AppSettings()) { _ in nil }
        defer {
            controller.close()
            if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        }
        controller.showWindow(nil)
        guard let well = controller.colorWells["accentHex"] else {
            throw TestFailure(message: "Selection color well is missing")
        }
        well.activate(true)
        try require(well.isActive, "The color well did not activate")
        controller.close()
        try require(!well.isActive, "Closing Settings kept its color well active")
    }
}
