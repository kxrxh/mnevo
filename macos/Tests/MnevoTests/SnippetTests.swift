import AppKit
import XCTest

@testable import Mnevo

final class SnippetTests: AppKitTestCase {
    func testNamedImageShowsItsNameAndPin() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let entry = try decoder.decode(
            HistoryEntry.self,
            from: Data(
                #"{"id":1,"title":"Reference diagram","kind":"Image","raw_bytes":1000,"stored_bytes":1000,"has_thumbnail":true,"pinned":true,"custom_title":"Reference diagram"}"#
                    .utf8))
        let cell = ClipCell()
        cell.configure(entry, shortcut: 1, image: nil, settings: AppSettings())

        try require(!cell.titleLabel.isHidden, "Naming an image must not hide its name")
        try require(!cell.thumbnailView.isHidden, "Naming an image must keep its thumbnail")
        try require(
            cell.subviews.contains {
                !$0.isHidden && $0.accessibilityLabel() == "Pinned"
            }, "Pinned snippets need a visible, accessible pin marker")

        let plain = HistoryEntry(
            id: 2, title: "Plain text", kind: "Text", rawBytes: 10, storedBytes: 10)
        cell.configure(plain, shortcut: 2, image: nil, settings: AppSettings())
        try require(
            !cell.titleLabel.isHidden && cell.thumbnailView.isHidden && cell.pinView.isHidden,
            "Reused cells must clear the previous snippet's thumbnail and pin")
    }

    func testContextMenuSelectsClickedRowWithoutCopying() throws {
        let controller = AppDelegate(clipboard: .withUniqueName())
        defer {
            controller.clipboard.releaseGlobally()
            controller.panel.close()
        }
        controller.setupWindow()
        controller.rows = [
            HistoryEntry(id: 1, title: "First", kind: "Text", rawBytes: 10, storedBytes: 10),
            HistoryEntry(id: 2, title: "Second", kind: "Text", rawBytes: 10, storedBytes: 10),
        ]
        controller.resultsReady = true
        controller.refreshHistoryControls()
        controller.table.reloadData()
        controller.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        var copied = false
        controller.table.copySelection = { copied = true }
        let point = controller.table.convert(
            NSPoint(x: 20, y: controller.table.rect(ofRow: 1).midY), to: nil)
        let event = NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: controller.panel.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
        let menu = controller.table.menu(for: event)

        try require(menu != nil, "Rows need a context menu")
        try require(
            controller.table.selectedRow == 1, "Context actions must target the clicked row")
        try require(!copied, "Right-clicking must not copy a clipboard item")
    }

    func testNameAndPinBridgePreservesOriginalFormats() throws {
        let storage = try Storage(path: ":memory:")
        let original = Data("{\\rtf1\\b Original formatting}".utf8)
        try storage.save(
            ClipboardCapture(
                title: "Original", kind: "Rich text",
                formats: [ClipboardFormat(item: 0, kind: "public.rtf", data: original)]))
        let id = try storage.page(query: "").entries[0].id
        try storage.save(
            ClipboardCapture(
                title: "Newer", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text", data: Data("Newer".utf8))
                ]))

        try storage.rename(id, name: "Reference notes")
        let named = try storage.page(query: "reference").entries
        try require(
            named.count == 1 && named[0].id == id && named[0].pinned
                && named[0].customTitle == "Reference notes",
            "Named snippets must be pinned and searchable")
        let ordered = try storage.page(query: "").entries
        try require(ordered.first?.id == id, "Pins must sort before newer clips")
        let formats = try storage.load(id)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try restore(formats, to: board)
        try require(
            board.data(forType: .rtf) == original,
            "A snippet name must not change copied formatting")

        try storage.rename(id, name: "")
        try storage.setPinned(id, pinned: false)
        let reset = try storage.page(query: "").entries
        try require(
            reset.last?.id == id && reset.last?.title == "Original"
                && reset.last?.customTitle == nil,
            "Resetting a name and unpinning must restore the original title and order")
    }

    func testContextPinKeepsItsTargetAcrossAHistoryReload() throws {
        let controller = AppDelegate(clipboard: .withUniqueName())
        controller.storage = try Storage(path: ":memory:")
        defer {
            controller.clipboard.releaseGlobally()
            controller.panel.close()
        }
        for title in ["Older", "Newer"] {
            try controller.storage.save(
                ClipboardCapture(
                    title: title, kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data(title.utf8))
                    ]))
        }
        controller.setupWindow()
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not load")
        controller.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        let targetID = controller.rows[1].id
        let menu = controller.selectionMenu()
        XCTAssertNil(menu.item(withTitle: "Preview"))
        let pin = menu.items[0]

        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not reload")
        try require(
            controller.table.selectedRow == 0, "Fixture must reset selection before the action")
        NSApplication.shared.sendAction(pin.action!, to: pin.target, from: pin)
        try require(
            pump(
                until: { controller.resultsReady && !controller.storageOperationPending },
                timeout: 1),
            "Context pin action did not finish")
        try require(
            controller.rows.first?.id == targetID && controller.rows.first?.pinned == true,
            "Reloading history while a menu is open must not pin a different item")
    }

    func testSnippetEditingProtectsClipboardAndRestoresSelection() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = AppDelegate(clipboard: board)
        controller.storage = try Storage(path: ":memory:")
        for title in ["Older", "Newer"] {
            try controller.storage.save(
                ClipboardCapture(
                    title: title, kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data(title.utf8))
                    ]))
        }
        controller.setupWindow()
        controller.panel.orderFront(nil)
        defer {
            controller.snippetEditor?.cancel(nil)
            controller.panel.close()
        }
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not load")
        controller.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        let id = controller.rows[1].id
        controller.togglePinSelected(nil)
        try require(
            pump(
                until: {
                    controller.resultsReady && !controller.storageOperationPending
                        && controller.rows.first?.id == id
                }, timeout: 1),
            "Pinning did not move the selected item to the top")
        try require(controller.table.selectedRow == 0, "Pinning must keep the same item selected")

        controller.renameSelected(nil)
        guard let editor = controller.snippetEditor else {
            throw TestFailure(message: "Name sheet did not open")
        }
        board.setString("Keep this clipboard", forType: .string)
        controller.copySelected(nil)
        try require(
            !controller.restoring && board.string(forType: .string) == "Keep this clipboard",
            "Editing a name must not copy a history item")
        editor.nameField.stringValue = String(repeating: "e\u{301}", count: 81)
        editor.save(nil)
        try require(
            !editor.saveButton.isEnabled && editor.window?.sheetParent != nil,
            "Names beyond 160 Unicode scalars must not save")
        controller.panel.orderOut(nil)
        try require(
            pump(until: { controller.snippetEditor == nil }, timeout: 1),
            "Hiding history must cancel its name sheet")
        let unchanged = try controller.storageQueue.sync {
            try controller.storage.page(query: "").entries[0]
        }
        try require(
            unchanged.customTitle == nil && unchanged.pinned,
            "Cancelling a name must not change the snippet")
    }

    func testOptionsMenuKeepsItsTargetAndEmptySelectionAcrossReloads() throws {
        let controller = AppDelegate(clipboard: .withUniqueName())
        controller.storage = try Storage(path: ":memory:")
        for title in ["Older", "Newer"] {
            try controller.storage.save(
                ClipboardCapture(
                    title: title, kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data(title.utf8))
                    ]))
        }
        controller.setupWindow()
        controller.setupMenu()
        defer {
            controller.clipboard.releaseGlobally()
            controller.panel.close()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not load")
        controller.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        XCTAssertNil(controller.optionsMenu.item(withTitle: "Preview Selected"))
        let targetID = controller.rows[1].id
        controller.optionsMenu.delegate?.menuWillOpen?(controller.optionsMenu)
        let pin = controller.optionsMenu.items.first {
            $0.action == #selector(AppDelegate.togglePinSelected(_:))
        }!

        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not reload")
        NSApplication.shared.sendAction(pin.action!, to: pin.target, from: pin)
        try require(
            pump(
                until: { controller.resultsReady && !controller.storageOperationPending },
                timeout: 1),
            "Options-menu action did not finish")
        try require(
            controller.rows.first?.id == targetID && controller.rows.first?.pinned == true,
            "Reloading history while More is open must not pin a different item")

        controller.table.deselectAll(nil)
        controller.optionsMenu.delegate?.menuWillOpen?(controller.optionsMenu)
        controller.reload(immediate: true)
        try require(pump(until: { controller.resultsReady }, timeout: 1), "History did not reload")
        let selectionActions: Set<Selector> = [
            #selector(AppDelegate.togglePinSelected(_:)), #selector(AppDelegate.renameSelected(_:)),
            #selector(AppDelegate.deleteSelected(_:)),
        ]
        let items = controller.optionsMenu.items.filter {
            $0.action.map(selectionActions.contains) == true
        }
        try require(
            items.count == 3 && items.allSatisfy { !controller.validateMenuItem($0) },
            "Opening More without a selection must not acquire a different target after a reload")
    }
}
