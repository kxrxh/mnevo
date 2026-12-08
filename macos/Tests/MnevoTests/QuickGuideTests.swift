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
            func findButton(_ view: NSView) -> NSButton? {
                if let button = view as? NSButton,
                    button.identifier?.rawValue == "guideOpenSettings"
                {
                    return button
                }
                return view.subviews.lazy.compactMap(findButton).first
            }
            guard let button = findButton(content) else {
                throw MnevoError(message: "Quick Guide is missing its Settings action")
            }
            button.performClick(nil)
        }
        try require(
            openedSettings && closedGuide, "Quick Guide actions did not open Settings and close")
        weak var oldGuide: HelpWindowController?
        autoreleasepool {
            controller.openGuide(nil)
            oldGuide = controller.helpWindow
            controller.helpWindow?.close()
        }
        try require(
            pump(until: { oldGuide == nil }, timeout: 1) && controller.helpWindow == nil,
            "Closed Quick Guide was retained")
    }
}
