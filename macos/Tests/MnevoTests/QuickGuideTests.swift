import AppKit
import XCTest

@testable import Mnevo

final class QuickGuideTests: AppKitTestCase {
    func testContentActionsAndWindowLifetime() throws {
        let controller = AppDelegate()
        controller.settings.openShortcut = nil
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer {
            controller.helpWindow?.close()
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        var openedSettings = false
        var closedGuide = false
        try autoreleasepool {
            let guide = HelpWindowController(settings: controller.settings, recording: false)
            defer { guide.close() }
            guide.onOpenSettings = { openedSettings = true }
            guide.onClose = { closedGuide = true }
            guard let content = guide.window?.contentView,
                let stack = content.subviews.first as? NSStackView
            else { throw MnevoError(message: "Quick Guide has no content") }
            content.layoutSubtreeIfNeeded()
            try require(
                content.bounds.insetBy(dx: -1, dy: -1).contains(stack.frame),
                "Quick Guide content exceeds its window")
            let button = try XCTUnwrap(findView("guideOpenSettings", in: content) as? NSButton)
            button.performClick(nil)
        }
        try require(
            openedSettings && closedGuide, "Quick Guide actions did not open Settings and close")
        weak var oldGuide: HelpWindowController?
        try autoreleasepool {
            controller.openGuide(nil)
            let guide = try XCTUnwrap(controller.helpWindow)
            oldGuide = guide
            guide.close()
        }
        try require(
            pump(until: { oldGuide == nil }, timeout: 5) && controller.helpWindow == nil,
            "Closed Quick Guide was retained")
    }
}
