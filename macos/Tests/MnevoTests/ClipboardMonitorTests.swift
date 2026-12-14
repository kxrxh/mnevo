import AppKit
import XCTest

@testable import Mnevo

final class ClipboardMonitorTests: AppKitTestCase {
    func testPauseInvalidatesQueuedAcquisitionAndSaveAcrossResume() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }
        for waitingForSave in [false, true] {
            let gate = DispatchSemaphore(value: 0)
            let queue = waitingForSave ? controller.storageQueue : controller.captureQueue
            queue.async { gate.wait() }
            defer { gate.signal() }
            board.clearContents()
            board.setString("before pause", forType: .string)
            controller.poll()
            if waitingForSave {
                try require(pump(until: { controller.pendingSave != nil }, timeout: 3))
            }
            controller.toggleRecording(NSMenuItem())
            controller.toggleRecording(NSMenuItem())
            gate.signal()
            try require(pump(until: { !controller.capturePending }, timeout: 3))
            XCTAssertTrue(
                try controller.storageQueue.sync {
                    try controller.storage.page(query: "").entries.isEmpty
                })
        }
    }

    func testTransientRetriesStopAndNeverReplayNewerChanges() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }
        board.setString("retry", forType: .string)
        let count = board.changeCount
        controller.lastCount = count
        let error = MnevoError(message: "busy", retryable: true)
        for expected in [1, 2, 0] {
            controller.captureFailed(error, changeCount: count)
            XCTAssertEqual(controller.captureRetryCount, expected)
        }
        controller.poll()
        XCTAssertFalse(controller.capturePending)
        controller.captureFailed(MnevoError(message: "oversized"), changeCount: count)
        XCTAssertEqual(controller.captureRetryCount, 0)
        controller.captureFailed(error, changeCount: count)
        controller.poll()
        try require(pump(until: { !controller.capturePending }, timeout: 3))
        XCTAssertEqual(controller.captureRetryCount, 0)
        XCTAssertEqual(
            try controller.storageQueue.sync {
                try controller.storage.page(query: "").entries.first?.title
            }, "retry")
        board.clearContents()
        board.setString("replacement", forType: .string)
        controller.captureFailed(error, changeCount: count)
        XCTAssertEqual(controller.captureRetryCount, 0)
    }

    func testOlderPageRefreshesAfterRetentionRemovesItsLastRow() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        try controller.storage.setHistoryLimits(HistoryLimits(items: 51))
        for i in 1...51 {
            let text = "row \(i)"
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
        defer { controller.panel.close() }
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 3))
        controller.olderPage(nil)
        try require(pump(until: { controller.resultsReady }, timeout: 3))
        let cursor = try XCTUnwrap(controller.cursor)
        XCTAssertEqual(controller.rows.map(\.title), ["row 1"])
        controller.lastCount = board.changeCount
        board.clearContents()
        XCTAssertTrue(board.setString("newest", forType: .string))
        XCTAssertTrue(controller.panel.isVisible)
        controller.poll()
        XCTAssertTrue(controller.capturePending)
        try require(
            pump(until: { !controller.capturePending && controller.resultsReady }, timeout: 3))
        XCTAssertNil(controller.captureIssue)
        XCTAssertTrue(
            try controller.storageQueue.sync {
                try controller.storage.page(query: "", before: cursor).entries.isEmpty
            })
        XCTAssertTrue(controller.rows.isEmpty)
        XCTAssertEqual(controller.cursor, cursor)
        XCTAssertTrue(controller.newest.isEnabled)
    }

    func testCaptureWaitsForItsWorkerWithoutBlockingHistoryReads() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("worker clipboard", forType: .string)
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }

        let gate = DispatchSemaphore(value: 0)
        controller.captureQueue.async { gate.wait() }
        defer {
            gate.signal()
            _ = pump(until: { !controller.capturePending }, timeout: 5)
        }
        controller.poll()
        try require(controller.capturePending, "Capture must be admitted before dispatch")
        let pending = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(pending.entries.isEmpty, "Capture ran before its worker became available")
        gate.signal()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "Capture did not finish after its worker became available")
        let entries = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(entries.entries.map(\.title) == ["worker clipboard"])
    }

    func testChangedClipboardIsRetriedAfterAnInFlightCapture() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("earlier clipboard", forType: .string)
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }

        let gate = DispatchSemaphore(value: 0)
        controller.captureQueue.async { gate.wait() }
        defer {
            gate.signal()
            _ = pump(until: { !controller.capturePending }, timeout: 5)
        }
        controller.poll()
        board.clearContents()
        board.setString("latest clipboard", forType: .string)
        controller.poll()
        gate.signal()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "Stale capture did not finish")
        let stale = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(stale.entries.isEmpty, "A queued capture read a different clipboard change")

        controller.poll()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "The next clipboard change was not captured")
        let entries = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(entries.entries.map(\.title) == ["latest clipboard"])
    }
    func testClearingHistoryDiscardsAnEarlierCapture() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("before clearing", forType: .string)
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }

        let gate = DispatchSemaphore(value: 0)
        controller.captureQueue.async { gate.wait() }
        defer {
            gate.signal()
            _ = pump(until: { !controller.capturePending }, timeout: 5)
        }
        controller.poll()
        controller.clearRecordedHistory()
        try require(
            pump(until: { !controller.storageOperationPending }, timeout: 5),
            "History clear did not finish")
        gate.signal()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "Pre-clear capture did not finish")
        let cleared = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(cleared.entries.isEmpty, "An earlier capture repopulated cleared history")

        board.clearContents()
        board.setString("after clearing", forType: .string)
        controller.poll()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "New capture did not resume after clearing history")
        let entries = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(entries.entries.map(\.title) == ["after clearing"])
    }

    func testCaptureErrorReleasesAdmissionForTheNextCopy() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        let items = (0..<257).map { index in
            let item = NSPasteboardItem()
            item.setString("item \(index)", forType: .string)
            return item
        }
        try require(board.writeObjects(items), "Cannot write the oversized item-count fixture")
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }

        controller.poll()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "A failed acquisition left capture blocked")
        try require(controller.captureIssue != nil, "An invalid capture did not report its error")
        let rejected = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(rejected.entries.isEmpty, "An invalid capture persisted partial history")

        board.clearContents()
        board.setString("next valid copy", forType: .string)
        controller.poll()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "Recording did not recover after an acquisition error")
        let entries = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(entries.entries.map(\.title) == ["next valid copy"])
        try require(controller.captureIssue == nil, "A successful capture retained the old error")
    }

    func testShutdownDoesNotWaitForOrSaveAnUnfinishedAcquisition() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("pending at shutdown", forType: .string)
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }

        let gate = DispatchSemaphore(value: 0)
        controller.captureQueue.async { gate.wait() }
        defer {
            gate.signal()
            _ = pump(until: { !controller.capturePending }, timeout: 5)
        }
        controller.poll()
        controller.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        gate.signal()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "An acquisition remained pending after shutdown")
        let entries = try controller.storageQueue.sync { try controller.storage.page(query: "") }
        try require(entries.entries.isEmpty, "An acquisition saved after shutdown began")
    }
}
