import AppKit
import XCTest

@testable import Mnevo

final class HistoryStateTests: AppKitTestCase {
    func testOptionsMenuReflectsSelectionRecordingAndShortcuts() throws {
        let controller = AppDelegate(clipboard: .withUniqueName())
        controller.setupWindow()
        defer {
            controller.clipboard.releaseGlobally()
            controller.panel.close()
        }
        controller.rows = [
            HistoryEntry(
                id: 1, title: "Text", kind: "Text", rawBytes: 4, storedBytes: 4,
                pinned: true, customTitle: "Notes")
        ]
        controller.table.reloadData()
        controller.table.selectRowIndexes([0], byExtendingSelection: false)
        controller.resultsReady = true
        controller.updateHistoryStatus()

        let menu = controller.makeOptionsMenu()
        menu.update()
        let commands = menu.items.filter { $0.action != nil || $0.hasSubmenu }
        XCTAssertEqual(
            commands.prefix(3).map(\.title), ["Unpin", "Rename Snippet…", "Delete Item"])
        XCTAssertTrue(commands.allSatisfy { $0.image != nil })
        XCTAssertNil(menu.item(withTitle: "Show Older Items"))
        XCTAssertNil(menu.item(withTitle: "Show Newest Items"))
        XCTAssertEqual(menu.item(withTitle: "Settings…")?.keyEquivalent, ",")
        XCTAssertEqual(menu.item(withTitle: "Quit Mnevo")?.keyEquivalent, "q")
        let pause = try XCTUnwrap(menu.item(withTitle: "Pause Recording"))
        controller.toggleRecording(pause)
        controller.storageOperationPending = true
        controller.updateHistoryStatus()
        let busy = controller.makeOptionsMenu()
        busy.update()
        XCTAssertEqual(busy.items.first?.title, "Resume Recording")
        XCTAssertNil(busy.item(withTitle: "Delete Item"))
        XCTAssertFalse(
            controller.validateMenuItem(try XCTUnwrap(menu.item(withTitle: "Delete Item"))))
    }

    func testPagingSearchRecoveryAndCopyCancellation() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.settings.openShortcut = nil
        controller.storage = try Storage(path: ":memory:")
        for index in 0..<51 {
            let text = index == 0 ? "apple" : "pear \(index)"
            try controller.storage.save(
                ClipboardCapture(
                    title: text, kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))
                    ]))
        }
        controller.setupWindow()
        controller.panel.orderFront(nil)
        defer {
            controller.helpWindow?.close()
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        func wait(_ condition: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(1)
            while !condition() && Date() < deadline {
                autoreleasepool {
                    _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
                }
            }
            return condition()
        }
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            if !condition() { throw MnevoError(message: message) }
        }
        let selectedRow = SelectionRow()
        selectedRow.isSelected = true
        selectedRow.isEmphasized = false
        try check(
            selectedRow.interiorBackgroundStyle == .emphasized,
            "Search-focused selection loses its contrasting text style")
        selectedRow.isSelected = false
        try check(
            selectedRow.interiorBackgroundStyle == .normal,
            "An unselected row retains selected text styling")
        controller.reload(immediate: true)
        try check(wait { controller.resultsReady }, "Release fixture history did not load")
        try check(
            controller.rows.count == 50 && controller.hasMore && controller.older.isEnabled,
            "First page must expose an older page")
        let first = controller.makeOptionsMenu()
        XCTAssertNotNil(first.item(withTitle: "Show Older Items"))
        XCTAssertNil(first.item(withTitle: "Show Newest Items"))
        controller.olderPage(nil)
        try check(wait { controller.resultsReady }, "Older page did not load")
        try check(
            controller.rows.count == 1 && !controller.hasMore && !controller.older.isEnabled
                && controller.newest.isEnabled,
            "Last page must expose Newest without offering an empty older page")
        let last = controller.makeOptionsMenu()
        XCTAssertNotNil(last.item(withTitle: "Show Newest Items"))
        XCTAssertNil(last.item(withTitle: "Show Older Items"))
        let lastCursor = controller.cursor
        controller.olderPage(nil)
        try check(controller.cursor == lastCursor, "Disabled Older action advanced past the end")
        controller.newestPage(nil)
        try check(
            wait { controller.resultsReady && controller.cursor == nil },
            "Newest did not return to the first page")
        controller.search.stringValue = "apple"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try check(
            wait { controller.resultsReady && controller.rows.count == 1 },
            "Search did not narrow results")
        try check(
            controller.panel.frame.height <= 160,
            "A single search result retains unused vertical space")
        controller.panel.makeFirstResponder(controller.table)
        controller.search.stringValue = ""
        guard let action = controller.search.action, let target = controller.search.target else {
            throw MnevoError(message: "Native search clear has no receiver")
        }
        _ = controller.search.sendAction(action, to: target)
        try check(
            wait { controller.resultsReady && controller.rows.count == 50 },
            "Clearing search while browsing rows did not restore results")
        let delete = NSMenuItem(
            title: "Delete Selected", action: #selector(AppDelegate.deleteSelected(_:)),
            keyEquivalent: "")
        controller.table.deselectAll(nil)
        try check(
            !controller.validateMenuItem(delete),
            "Delete must be disabled without a selection")
        controller.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        controller.storageOperationPending = true
        try check(
            !controller.validateMenuItem(delete),
            "Delete must be disabled during maintenance")
        controller.storageOperationPending = false
        controller.recording = false
        controller.reload(immediate: true)
        try check(wait { controller.resultsReady }, "Paused history did not load")
        try check(
            controller.message.stringValue.hasPrefix("Paused"), "Refreshing hid the paused state")
        controller.openShortcutIssue = "Shortcut test conflict"
        controller.updateHistoryStatus()
        try check(
            controller.message.stringValue.contains("shortcut unavailable"),
            "Shortcut setup failure disappeared from status")
        controller.openShortcutIssue = nil
        controller.recording = true
        controller.captureIssue = "Synthetic capture failure"
        controller.reload(immediate: true)
        try check(
            wait { controller.resultsReady }, "ClipboardCapture status refresh did not finish")
        try check(
            controller.message.stringValue == "Last copy wasn’t saved"
                && controller.message.toolTip == "Synthetic capture failure",
            "Refreshing discarded a capture failure")
        controller.captureIssue = nil
        controller.search.stringValue = String(repeating: "x", count: 1025)
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try check(
            controller.historyLoadFailed && controller.retryButton.title == "Clear Search"
                && controller.emptyLabel.stringValue == "Search is too long.",
            "Long searches need a clear recovery state")
        controller.retryButton.performClick(nil)
        try check(
            wait { controller.resultsReady } && controller.search.stringValue.isEmpty,
            "Clear Search did not recover a long query")
        controller.showHistoryLoadError(MnevoError(message: "Synthetic read failure"))
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        try check(
            !controller.emptyLabel.isHidden && !controller.retryButton.isHidden
                && controller.historyLoadFailed, "History failure must show an error and retry")
        try check(
            controller.panel.frame.height <= 160
                && controller.message.toolTip == "Synthetic read failure",
            "History error must stay compact and retain its detail")
        controller.retryButton.performClick(nil)
        try check(wait { controller.resultsReady }, "Retry did not recover history")
        try check(
            controller.retryButton.isHidden && !controller.historyLoadFailed,
            "Retry left stale error controls")
        board.setString("keep this clipboard", forType: .string)
        let gate = DispatchSemaphore(value: 0)
        controller.storageQueue.async { gate.wait() }
        defer { gate.signal() }
        controller.search.stringValue = "apple"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        controller.copySelected(nil)
        try check(
            controller.copyAfterSearch != nil, "Return did not queue behind its pending search")
        controller.panel.orderOut(nil)
        try check(
            controller.copyAfterSearch == nil,
            "Closing history did not cancel its search-copy intent")
        gate.signal()
        try check(wait { controller.resultsReady }, "Cancelled search did not finish safely")
        try check(
            board.string(forType: .string) == "keep this clipboard",
            "Cancelled search copied after the popup closed")
    }
}
