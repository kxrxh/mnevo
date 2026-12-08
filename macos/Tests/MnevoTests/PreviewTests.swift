import AppKit
import XCTest

@testable import Mnevo

final class PreviewTests: AppKitTestCase {
    func testDwellTimingAndKeyboardFocus() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        var item = ClipboardCapture(
            title: "Preview text", kind: "Text",
            formats: [
                ClipboardFormat(
                    item: 0, kind: "public.utf8-plain-text", data: Data("Preview text".utf8))
            ])
        item.preview = Data("Preview text".utf8)
        try controller.storage.save(item)
        controller.setupWindow()
        defer {
            controller.closePreview()
            controller.panel.close()
        }
        controller.rows = try controller.storage.json("list", as: [HistoryEntry].self)
        controller.table.reloadData()
        controller.panel.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        controller.hoverRow(0)
        try require(
            !pump(until: { controller.previewPane != nil }, timeout: 1.1),
            "brief hover must not open preview")
        controller.hoverRow(0)
        try require(
            !pump(until: { controller.previewPane != nil }, timeout: 1.1),
            "movement must restart dwell delay")
        try require(
            pump(until: { controller.previewPane?.isVisible == true }, timeout: 1.2),
            "stationary hover should open after two seconds")
        controller.hoverRow(0, delay: 0, focus: true)
        guard let shown = controller.previewPane else {
            throw MnevoError(message: "Preview disappeared")
        }
        let focused = pump(
            until: { shown.isKeyWindow && shown.firstResponder === shown.text }, timeout: 0.5)
        var activationDenied = false
        if !focused {
            if NSApplication.shared.isActive {
                throw MnevoError(message: "The active preview did not acquire keyboard focus")
            }
            activationDenied = true
        }
        controller.panel.orderOut(nil)
        try require(controller.previewPane == nil, "closing history must release the preview")
        controller.panel.close()
        if activationDenied {
            throw XCTSkip(
                "macOS declined activation; preview key-window focus needs an interactive check")
        }
    }
}
