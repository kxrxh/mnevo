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
            commands.prefix(3).map(\.title), ["Unpin", "Rename Snippet", "Delete Item"])
        XCTAssertTrue(commands.allSatisfy { $0.image != nil })
        XCTAssertNil(menu.item(withTitle: "Show Older Items"))
        XCTAssertNil(menu.item(withTitle: "Show Newest Items"))
        XCTAssertEqual(menu.item(withTitle: "Settings")?.keyEquivalent, ",")
        XCTAssertEqual(menu.item(withTitle: "Quit Mnevo")?.keyEquivalent, "q")
        controller.table.deselectAll(nil)
        XCTAssertNil(controller.makeOptionsMenu().item(withTitle: "Delete Item"))
        controller.table.selectRowIndexes([0], byExtendingSelection: false)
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

    func testSelectedRowKeepsContrastWhenSearchHasFocus() {
        let row = SelectionRow()
        row.isSelected = true
        row.isEmphasized = false
        XCTAssertEqual(row.interiorBackgroundStyle, .emphasized)
        row.isSelected = false
        XCTAssertEqual(row.interiorBackgroundStyle, .normal)
    }

    private func makeHistory() throws -> AppDelegate {
        let controller = AppDelegate(clipboard: .withUniqueName())
        addTeardownBlock {
            controller.panel?.close()
            controller.clipboard.releaseGlobally()
        }
        controller.storage = try Storage(path: ":memory:")
        try controller.storage.saveText("apple")
        controller.setupWindow()
        controller.panel.orderFront(nil)
        return controller
    }

    func testPagingAndClearingSearchRestoreTheFirstPage() throws {
        let controller = try makeHistory()
        for index in 1...50 {
            try controller.storage.saveText("pear \(index)")
        }
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 5), "History did not load")
        try require(
            controller.rows.count == 50 && controller.hasMore && controller.older.isEnabled,
            "First page must expose an older page")
        let first = controller.makeOptionsMenu()
        XCTAssertNotNil(first.item(withTitle: "Show Older Items"))
        XCTAssertNil(first.item(withTitle: "Show Newest Items"))
        controller.olderPage(nil)
        try require(pump(until: { controller.resultsReady }, timeout: 5), "Older page did not load")
        try require(
            controller.rows.count == 1 && !controller.hasMore && !controller.older.isEnabled
                && controller.newest.isEnabled,
            "Last page must expose Newest without offering an empty older page")
        let last = controller.makeOptionsMenu()
        XCTAssertNotNil(last.item(withTitle: "Show Newest Items"))
        XCTAssertNil(last.item(withTitle: "Show Older Items"))
        let lastCursor = controller.cursor
        controller.olderPage(nil)
        try require(controller.cursor == lastCursor, "Disabled Older action advanced past the end")
        controller.newestPage(nil)
        try require(
            pump(until: { controller.resultsReady && controller.cursor == nil }, timeout: 5),
            "Newest did not return to the first page")
        controller.search.stringValue = "apple"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try require(
            pump(until: { controller.resultsReady && controller.rows.count == 1 }, timeout: 5),
            "Search did not narrow results")
        try require(
            controller.panel.frame.height <= 160,
            "A single search result retains unused vertical space")
        controller.panel.makeFirstResponder(controller.table)
        controller.search.stringValue = ""
        guard let action = controller.search.action, let target = controller.search.target else {
            throw MnevoError(message: "Native search clear has no receiver")
        }
        _ = controller.search.sendAction(action, to: target)
        try require(
            pump(until: { controller.resultsReady && controller.rows.count == 50 }, timeout: 5),
            "Clearing search while browsing rows did not restore results")
        XCTAssertTrue(controller.hasMore)
        XCTAssertNil(controller.cursor)
    }

    func testReloadPreservesRecordingStatusAndErrors() throws {
        let controller = try makeHistory()
        controller.recording = false
        controller.reload(immediate: true)
        try require(
            pump(until: { controller.resultsReady }, timeout: 5), "Paused history did not load")
        try require(
            controller.message.stringValue.hasPrefix("Paused"), "Refreshing hid the paused state")
        controller.openShortcutIssue = "Shortcut test conflict"
        controller.updateHistoryStatus()
        try require(
            controller.message.stringValue.contains("shortcut unavailable"),
            "Shortcut setup failure disappeared from status")
        controller.openShortcutIssue = nil
        controller.recording = true
        controller.captureIssue = "Synthetic capture failure"
        controller.reload(immediate: true)
        try require(
            pump(until: { controller.resultsReady }, timeout: 5),
            "Capture status refresh did not finish")
        try require(
            controller.message.stringValue == "Last copy wasn’t saved"
                && controller.message.toolTip == "Synthetic capture failure",
            "Refreshing discarded a capture failure")
    }

    func testLongSearchAndReadFailureOfferRecovery() throws {
        let controller = try makeHistory()
        controller.search.stringValue = String(repeating: "x", count: 1025)
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try require(
            controller.historyLoadFailed && controller.retryButton.title == "Clear Search"
                && controller.emptyLabel.stringValue == "Search is too long.",
            "Long searches need a clear recovery state")
        controller.retryButton.performClick(nil)
        try require(
            pump(until: { controller.resultsReady }, timeout: 5)
                && controller.search.stringValue.isEmpty,
            "Clear Search did not recover a long query")
        controller.showHistoryLoadError(MnevoError(message: "Synthetic read failure"))
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        try require(
            !controller.emptyLabel.isHidden && !controller.retryButton.isHidden
                && controller.historyLoadFailed, "History failure must show an error and retry")
        try require(
            controller.panel.frame.height <= 160
                && controller.message.toolTip == "Synthetic read failure",
            "History error must stay compact and retain its detail")
        controller.retryButton.performClick(nil)
        try require(
            pump(until: { controller.resultsReady }, timeout: 5), "Retry did not recover history")
        try require(
            controller.retryButton.isHidden && !controller.historyLoadFailed,
            "Retry left stale error controls")
    }

    func testClosingHistoryCancelsCopyQueuedBehindSearch() throws {
        let controller = try makeHistory()
        let board = controller.clipboard
        board.setString("keep this clipboard", forType: .string)
        let gate = DispatchSemaphore(value: 0)
        controller.storageQueue.async { gate.wait() }
        defer { gate.signal() }
        controller.search.stringValue = "apple"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        controller.copySelected(nil)
        try require(
            controller.copyAfterSearch != nil, "Return did not queue behind its pending search")
        controller.panel.orderOut(nil)
        try require(
            controller.copyAfterSearch == nil,
            "Closing history did not cancel its search-copy intent")
        gate.signal()
        try require(
            pump(until: { controller.resultsReady && !controller.restoring }, timeout: 5),
            "Cancelled search did not finish safely")
        try require(
            board.string(forType: .string) == "keep this clipboard",
            "Cancelled search copied after the popup closed")
    }
}
