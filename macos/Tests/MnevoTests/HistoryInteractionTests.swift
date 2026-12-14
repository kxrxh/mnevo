import AppKit
import XCTest

@testable import Mnevo

final class HistoryInteractionTests: AppKitTestCase {
    func testDeferredCopyUsesOriginalClipboardVersionAndDismissalCancelsRestore() throws {
        let board = NSPasteboard.withUniqueName()
        let controller = AppDelegate(clipboard: board)
        defer { finishClipboardWork(controller, board: board) }
        controller.storage = try Storage(path: ":memory:")
        try controller.storage.save(
            ClipboardCapture(
                title: "orchard", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text", data: Data("orchard".utf8))
                ]))
        controller.setupWindow()
        board.setString("initial", forType: .string)
        controller.lastCount = board.changeCount
        let gate = DispatchSemaphore(value: 0)
        controller.storageQueue.async { gate.wait() }
        defer { gate.signal() }
        controller.search.stringValue = "orch"
        controller.searchChanged(nil)
        controller.copySelected(nil)
        XCTAssertEqual(controller.copyAfterSearch, board.changeCount)
        board.clearContents()
        board.setString("new user copy", forType: .string)
        gate.signal()
        try require(pump(until: { controller.resultsReady && !controller.restoring }, timeout: 3))
        XCTAssertEqual(board.string(forType: .string), "new user copy")
        controller.poll()
        try require(pump(until: { !controller.capturePending }, timeout: 3))
        XCTAssertEqual(
            try controller.storageQueue.sync {
                try controller.storage.page(query: "").entries.first?.title
            }, "new user copy")

        for deactivate in [false, true] {
            controller.panel.orderFront(nil)
            controller.reload(immediate: true)
            try require(pump(until: { controller.resultsReady }, timeout: 3))
            let block = DispatchSemaphore(value: 0)
            controller.storageQueue.async { block.wait() }
            controller.copySelected(nil)
            XCTAssertTrue(controller.restoring)
            if deactivate {
                controller.applicationDidResignActive(
                    Notification(name: NSApplication.didResignActiveNotification))
            } else {
                controller.panel.cancelOperation(nil)
            }
            block.signal()
            controller.storageQueue.sync {}
            let drained = expectation(description: "restore callback")
            DispatchQueue.main.async { drained.fulfill() }
            wait(for: [drained], timeout: 2)
            XCTAssertFalse(controller.restoring)
            XCTAssertEqual(board.string(forType: .string), "new user copy")
        }
    }

    func testPendingCopyPreservesAndRecordsNewerClipboardWrite() throws {
        let board = NSPasteboard.withUniqueName()
        board.setString("original clipboard", forType: .string)
        let controller = AppDelegate(clipboard: board)
        defer { finishClipboardWork(controller, board: board) }
        controller.storage = try Storage(path: ":memory:")
        try controller.storage.save(
            ClipboardCapture(
                title: "old history entry", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text",
                        data: Data("old history entry".utf8))
                ]))
        controller.setupWindow()
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 5), "History did not load")
        controller.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        controller.lastCount = board.changeCount

        let gate = DispatchSemaphore(value: 0)
        controller.storageQueue.async { gate.wait() }
        defer { gate.signal() }
        controller.copySelected(nil)
        try require(controller.restoring, "Copy must wait for the storage queue")
        board.clearContents()
        board.setString("newer user copy", forType: .string)
        gate.signal()

        try require(pump(until: { !controller.restoring }, timeout: 5), "Copy did not finish")
        try require(
            board.string(forType: .string) == "newer user copy",
            "An older history load overwrote a newer clipboard write")
        try require(
            controller.lastCount != board.changeCount,
            "The cancelled restore hid the newer write from clipboard monitoring")
        try require(controller.table.isEnabled, "The cancelled copy left history controls disabled")
        try require(controller.message.stringValue != "Copying…", "Copy status did not finish")

        controller.poll()
        try require(
            pump(until: { !controller.capturePending }, timeout: 5),
            "Monitoring did not finish saving the newer clipboard write")
        let newest = try controller.storageQueue.sync {
            try controller.storage.page(query: "").entries.first
        }
        try require(newest?.title == "newer user copy", "The newer copy was not recorded")
    }

    func testCopyWaitsForSearchAndCapture() throws {
        var failures: [String] = []
        for pendingCapture in [false, true] {
            let board = NSPasteboard.withUniqueName()
            let controller = AppDelegate(clipboard: board)
            defer { finishClipboardWork(controller, board: board) }
            controller.storage = try Storage(path: ":memory:")
            try controller.storage.save(
                ClipboardCapture(
                    title: "orchard", kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text",
                            data: Data("orchard result".utf8))
                    ]))
            try controller.storage.save(
                ClipboardCapture(
                    title: "old", kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data("old result".utf8))
                    ]))
            controller.setupWindow()
            controller.reload()
            guard pump(until: { controller.rows.count == 2 }, timeout: 5) else {
                throw MnevoError(message: "History did not load")
            }
            controller.table.selectRowIndexes(
                IndexSet(integer: pendingCapture ? 1 : 0), byExtendingSelection: false)
            if pendingCapture {
                board.setString("captured content", forType: .string)
                controller.lastCount = board.changeCount - 1
                controller.poll()
            } else {
                controller.search.stringValue = "orchard"
                controller.controlTextDidChange(
                    Notification(name: NSControl.textDidChangeNotification))
            }
            controller.copySelected(nil)
            let copied = pump(
                until: { board.string(forType: .string) == "orchard result" }, timeout: 5)
            if !copied {
                failures.append(
                    pendingCapture
                        ? "copy was lost during capture persistence"
                        : "Return copied stale search results")
            }
        }
        if !failures.isEmpty { throw MnevoError(message: failures.joined(separator: "; ")) }
    }

    private func finishClipboardWork(_ controller: AppDelegate, board: NSPasteboard) {
        guard pump(until: { !controller.capturePending && !controller.restoring }, timeout: 5)
        else {
            XCTFail("Clipboard work did not finish before test cleanup")
            return
        }
        controller.panel?.close()
        board.releaseGlobally()
    }

    func testSelectAllUsesResponderChain() throws {
        let controller = AppDelegate()
        controller.setupWindow()
        let previousMenu = NSApplication.shared.mainMenu
        defer {
            controller.panel.close()
            NSApplication.shared.mainMenu = previousMenu
        }
        controller.installMainMenu()
        controller.panel.makeKeyAndOrderFront(nil)
        controller.search.stringValue = "Search with several words"
        controller.panel.makeFirstResponder(controller.search)
        controller.search.selectText(nil)
        guard let editor = controller.search.currentEditor() as? NSTextView else {
            throw MnevoError(message: "Search field editor did not acquire focus")
        }
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: controller.panel.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
        let menuItems: [NSMenuItem] = NSApplication.shared.mainMenu?.items ?? []
        let commands: [NSMenuItem] = menuItems.flatMap { menuItem in
            menuItem.submenu?.items ?? []
        }
        guard
            let item = commands.first(where: {
                $0.keyEquivalent == "a" && $0.keyEquivalentModifierMask == .command
            }), item.target == nil
        else {
            throw MnevoError(
                message: "Command-A is missing its standard responder-chain menu command")
        }
        // Command-launched tests may have no key window, so provide the real field editor as the receiver.
        item.target = editor
        defer { item.target = nil }
        let handled = NSApplication.shared.mainMenu?.performKeyEquivalent(with: event) == true
        guard
            handled
                && editor.selectedRange() == NSRange(location: 0, length: editor.string.utf16.count)
        else {
            throw MnevoError(
                message: "Command-A did not select all search text through the application menu")
        }
    }
}
