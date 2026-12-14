import AppKit
import XCTest

@testable import Mnevo

final class PreviewTests: AppKitTestCase {
    func testSpacePreviewsEmptySearchWithoutInterruptingSearchText() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        try controller.storage.save(
            ClipboardCapture(
                title: "Preview text", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text", data: Data("Preview text".utf8))
                ]))
        controller.setupWindow()
        defer {
            controller.pendingSearch?.cancel()
            controller.closePreview()
            controller.storageQueue.sync {}
            controller.panel.close()
        }
        controller.panel.orderFront(nil)
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 5), "History did not load")
        controller.panel.makeFirstResponder(controller.search)
        controller.search.selectText(nil)
        let editor = try XCTUnwrap(controller.search.currentEditor() as? NSTextView)
        let space = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: controller.panel.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))

        try require(
            controller.handleLocalShortcut(space),
            "Space must preview the selected result when the focused search is empty")
        try require(
            pump(until: { controller.previewPane?.isVisible == true }, timeout: 2),
            "Space did not open the preview")
        XCTAssertEqual(controller.previewPane?.text.string, "Preview text")
        XCTAssertEqual(editor.string, "")

        controller.closePreview()
        controller.panel.makeFirstResponder(controller.search)
        controller.search.selectText(nil)
        let searchEditor = try XCTUnwrap(controller.search.currentEditor() as? NSTextView)
        searchEditor.insertText("two", replacementRange: searchEditor.selectedRange())
        XCTAssertFalse(controller.handleLocalShortcut(space), "Search phrases must allow spaces")
        searchEditor.keyDown(with: space)
        searchEditor.insertText("words", replacementRange: searchEditor.selectedRange())
        XCTAssertEqual(searchEditor.string, "two words")
        XCTAssertNil(controller.previewPane)
    }

    func testQueuedPreviewRemainsCancellableUntilStorageIsAvailable() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        controller.rows = [
            HistoryEntry(id: 1, title: "Queued", kind: "Text", rawBytes: 0, storedBytes: 0)
        ]
        controller.table.reloadData()
        controller.panel.orderFront(nil)
        let gate = DispatchSemaphore(value: 0)
        controller.storageQueue.async { gate.wait() }
        defer {
            gate.signal()
            controller.storageQueue.sync {}
            controller.closePreview()
            controller.panel.close()
        }

        controller.hoverRow(0, delay: 0)
        let pending = try XCTUnwrap(controller.pendingPreview)
        var completed = false
        pending.notify(queue: .main) { completed = true }
        try require(
            !pump(until: { completed }, timeout: 0.1),
            "Preview work must remain queued and cancellable while storage is busy")
        controller.closePreview()
        gate.signal()
        try require(pump(until: { completed }, timeout: 1), "Cancelled preview did not finish")
        try require(controller.previewPane == nil, "Cancelled preview was presented")
    }

    func testSourceAppIconAndUnknownSourceFallback() throws {
        let parent = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 480),
            styleMask: .borderless, backing: .buffered, defer: false)
        let pane = PreviewPane()
        defer {
            pane.dismiss()
            parent.close()
        }
        let entry = HistoryEntry(
            id: 1, title: "Notes", kind: "Text", rawBytes: 1024, storedBytes: 1024)
        pane.show(
            entry: entry, info: PreviewInfo(kind: "text", detail: "TextEdit · 1024 × 512"),
            bytes: Data("Notes".utf8), beside: parent)

        XCTAssertTrue(pane.details.stringValue.contains("TextEdit"))
        try require(
            pump(until: { pane.details.stringValue.contains("\u{fffc}") }, timeout: 3),
            "Icon did not arrive asynchronously")
        let metadata = pane.details.attributedStringValue
        let secondLine = (metadata.string as NSString).range(of: "\n").upperBound
        let attachment =
            metadata.attribute(.attachment, at: secondLine, effectiveRange: nil)
            as? NSTextAttachment
        try require(attachment?.image != nil, "Source app icon is missing before the app name")
        try require(
            metadata.string.contains("TextEdit · 1024 × 512"),
            "Source name and image dimensions must remain readable")

        pane.show(
            entry: entry,
            info: PreviewInfo(kind: "text", detail: "Mnevo Missing App 7B5E · 1024 × 512"),
            bytes: Data("Notes".utf8), beside: parent)
        var hasIcon = false
        pane.details.attributedStringValue.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: pane.details.attributedStringValue.length)
        ) { value, _, _ in hasIcon = hasIcon || value != nil }
        try require(!hasIcon, "Unknown source must not keep the previous app's icon")
        try require(
            pane.details.stringValue.contains("Mnevo Missing App 7B5E · 1024 × 512"),
            "Unknown source metadata must still display")

        pane.show(
            entry: entry, info: PreviewInfo(kind: "text", detail: "TextEdit"), bytes: nil,
            beside: parent)
        pane.dismiss()
        _ = pump(until: { false }, timeout: 0.1)
        try require(pane.details.stringValue.isEmpty, "Dismissed previews must release app icons")
    }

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
