import AppKit
import XCTest

@testable import Mnevo

final class SettingsLayoutTests: AppKitTestCase {
    func testShortTabsStayTopAligned() throws {
        let controller = SettingsWindowController(settings: AppSettings()) { _ in nil }
        guard let window = controller.window,
            let tabs = window.contentViewController as? NSTabViewController
        else {
            throw TestFailure(message: "Settings tabs are unavailable")
        }
        window.setContentSize(NSSize(width: 620, height: 820))
        for index in tabs.tabViewItems.indices {
            tabs.selectedTabViewItemIndex = index
            guard let page = tabs.tabViewItems[index].viewController?.view else {
                throw TestFailure(message: "Settings page is unavailable")
            }
            window.contentView?.layoutSubtreeIfNeeded()
            page.layoutSubtreeIfNeeded()
            guard let scroll = page.subviews.compactMap({ $0 as? NSScrollView }).first,
                let document = scroll.documentView,
                let stack = document.subviews.compactMap({ $0 as? NSStackView }).first,
                let reset = page.subviews.compactMap({ $0 as? NSButton }).first(where: {
                    $0.identifier?.rawValue == "resetAllSettings"
                })
            else {
                throw TestFailure(message: "Settings layout is incomplete")
            }
            let clip = scroll.contentView
            let viewportTop = clip.convert(
                NSPoint(
                    x: clip.bounds.midX, y: clip.isFlipped ? clip.bounds.minY : clip.bounds.maxY),
                to: page)
            let contentTop = stack.convert(
                NSPoint(
                    x: stack.bounds.midX, y: stack.isFlipped ? stack.bounds.minY : stack.bounds.maxY
                ), to: page)
            let gap = abs(viewportTop.y - contentTop.y)
            try require(
                abs(gap - 24) <= 1,
                "\(tabs.tabViewItems[index].label) content must start 24 pt below the viewport top; found \(gap) pt"
            )
            try require(
                document.frame.height >= clip.bounds.height - 1,
                "Short settings pages must fill the viewport")
            try require(
                reset.frame.width <= reset.intrinsicContentSize.width + 1,
                "Reset All Settings must keep its compact intrinsic width")
        }
        window.close()
    }

    func testSampleAndShortcutFeedbackUpdate() throws {
        let controller = SettingsWindowController(settings: AppSettings()) { _ in nil }
        defer { controller.close() }
        guard let tabs = controller.window?.contentViewController as? NSTabViewController else {
            throw TestFailure(message: "Missing appearance tabs")
        }
        func find(_ identifier: String, in view: NSView) -> NSView? {
            if view.identifier?.rawValue == identifier { return view }
            return view.subviews.lazy.compactMap { find(identifier, in: $0) }.first
        }
        tabs.selectedTabViewItemIndex = 2
        var chosen = AppSettings()
        chosen.theme = .light
        chosen.surface = .solid
        chosen.fontSize = 18
        chosen.cornerRadius = 20
        chosen.opacity = 0.65
        chosen.useCustomBackground = true
        chosen.backgroundHex = "#000000"
        chosen.accentHex = "#FFDD00"
        controller.update(chosen)
        guard let appearance = tabs.tabViewItems[2].viewController?.view,
            let preview = find("appearancePreviewSurface", in: appearance) as? AppearanceSurface,
            let title = find("appearancePreviewTitle", in: appearance) as? NSTextField,
            let body = find("appearancePreviewBody", in: appearance) as? NSTextField
        else { throw TestFailure(message: "Appearance preview is incomplete") }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try require(
            title.font?.pointSize == 18 && title.textColor?.mnevoHexString == "#000000"
                && body.textColor?.mnevoHexString == "#FFFFFF",
            "Appearance preview must update font size and contrast-aware selection/body colors")
        try require(
            preview.layer?.cornerRadius == 20 && preview.alphaValue == 1
                && preview.content.alphaValue == 1,
            "Appearance preview must use the selected corners while keeping its content opaque")
        tabs.selectedTabViewItemIndex = 0
        controller.updateOpenShortcutIssue("Open shortcut unavailable. Choose another shortcut.")
        guard let general = tabs.tabViewItems[0].viewController?.view,
            let issue = find("openShortcutIssue", in: general) as? NSTextField,
            let clear = find("open", in: general) as? NSButton
        else { throw TestFailure(message: "Shortcut feedback is incomplete") }
        try require(
            !issue.isHidden && issue.stringValue.contains("unavailable"),
            "Startup shortcut failures must appear beside the Open history recorder")
        chosen.openShortcut = nil
        controller.update(chosen)
        try require(
            !issue.isHidden && !clear.isEnabled,
            "Unrelated refreshes must preserve startup feedback and disable clearing an absent shortcut"
        )
        controller.updateOpenShortcutIssue(nil)
        try require(
            issue.isHidden && issue.superview?.isHidden == true,
            "Clearing startup feedback must remove its row without leaving a gap")
    }
}
