import AppKit
import XCTest

@testable import Mnevo

final class MemoryTests: AppKitTestCase {
    func testHiddenThumbnailsReleaseAndRejectStaleCallbacks() throws {
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aO1sAAAAASUVORK5CYII="
        )!
        for reopenBeforeCompletion in [false, true] {
            let controller = AppDelegate()
            controller.storage = try Storage(path: ":memory:")
            var capture = ClipboardCapture(
                title: "Thumbnail memory fixture", kind: "Image",
                formats: [ClipboardFormat(item: 0, kind: "public.png", data: png)])
            capture.thumbnail = png
            try controller.storage.save(capture)
            controller.setupWindow()
            controller.rows = try controller.storage.json("list", as: [HistoryEntry].self)
            let id = controller.rows[0].id
            let firstGate = DispatchSemaphore(value: 0)
            let secondGate = DispatchSemaphore(value: 0)
            let secondStarted = DispatchSemaphore(value: 0)
            controller.storageQueue.async { firstGate.wait() }
            defer {
                firstGate.signal()
                secondGate.signal()
                controller.storageQueue.sync {}
                controller.panel.close()
            }
            controller.panel.orderFront(nil)
            controller.table.reloadData()
            controller.panel.contentView?.layoutSubtreeIfNeeded()
            guard
                let cell = controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true)
                    as? ClipCell
            else {
                throw MnevoError(message: "Thumbnail fixture did not create a table cell")
            }
            guard !controller.pendingImages.isEmpty else {
                throw MnevoError(message: "Thumbnail read did not queue")
            }
            controller.images.setObject(
                NSImage(size: NSSize(width: 1, height: 1)), forKey: NSNumber(value: id))
            cell.thumbnailView.image = controller.images.object(forKey: NSNumber(value: id))
            controller.panel.orderOut(nil)
            guard
                controller.images.object(forKey: NSNumber(value: id)) == nil
                    && cell.thumbnailView.image == nil
            else {
                throw MnevoError(
                    message: "Hiding history retained decoded thumbnails in its cache or cells")
            }
            controller.storageQueue.async {
                secondStarted.signal()
                secondGate.wait()
            }
            if reopenBeforeCompletion {
                controller.panel.orderFront(nil)
                controller.table.reloadData()
                _ = controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true)
            }
            firstGate.signal()
            guard secondStarted.wait(timeout: .now() + 1) == .success else {
                throw MnevoError(message: "Thumbnail read did not reach its completion gate")
            }
            _ = pump(until: { false }, timeout: 0.05)
            guard controller.images.object(forKey: NSNumber(value: id)) == nil else {
                throw MnevoError(
                    message: "A stale thumbnail callback repopulated the cleared cache")
            }
            if reopenBeforeCompletion && controller.pendingImages.isEmpty {
                throw MnevoError(
                    message:
                        "A stale thumbnail callback erased the reopened history's pending request")
            }
            secondGate.signal()
            if !reopenBeforeCompletion {
                controller.panel.orderFront(nil)
                controller.table.reloadData()
                _ = controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true)
            }
            guard
                pump(
                    until: {
                        controller.images.object(forKey: NSNumber(value: id)) != nil
                            && controller.pendingImages.isEmpty
                    }, timeout: 1)
            else {
                throw MnevoError(message: "Reopened history did not load its current thumbnail")
            }
            let recycled = ClipCell()
            controller.panel.contentView?.addSubview(recycled)
            recycled.thumbnailView.image = controller.images.object(forKey: NSNumber(value: id))
            recycled.removeFromSuperview()
            guard recycled.thumbnailView.image == nil else {
                throw MnevoError(message: "A detached reusable cell retained its thumbnail")
            }
            controller.panel.contentView?.addSubview(recycled)
            recycled.configure(
                controller.rows[0], shortcut: 1,
                image: controller.images.object(forKey: NSNumber(value: id)),
                settings: controller.settings)
            guard recycled.thumbnailView.image != nil else {
                throw MnevoError(message: "A reused cell did not restore its current thumbnail")
            }
            recycled.removeFromSuperview()
            guard
                let activeCell = controller.table.view(atColumn: 0, row: 0, makeIfNecessary: true)
                    as? ClipCell
            else {
                throw MnevoError(message: "Deactivation fixture did not expose its current cell")
            }
            activeCell.thumbnailView.image = controller.images.object(forKey: NSNumber(value: id))
            controller.applicationDidResignActive(
                Notification(name: NSApplication.didResignActiveNotification))
            guard
                controller.images.object(forKey: NSNumber(value: id)) == nil
                    && activeCell.thumbnailView.image == nil
            else {
                throw MnevoError(message: "Deactivating Mnevo retained decoded thumbnails")
            }
        }
    }

    func testSettingsReleaseAndReopenWithSavedState() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.settings.openShortcut = nil
        controller.settings.historyLimit = 25
        controller.settings.fontSize = 17
        controller.setupWindow()
        defer {
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        func findLimit(in view: NSView) -> NSTextField? {
            if view.identifier?.rawValue == "historyLimit" { return view as? NSTextField }
            return view.subviews.lazy.compactMap { findLimit(in: $0) }.first
        }
        weak var closed: SettingsWindowController?
        try autoreleasepool {
            controller.openSettings(nil)
            controller.settingsWindow?.selectStorageTab()
            guard let content = controller.settingsWindow?.window?.contentView,
                let limit = findLimit(in: content)
            else {
                throw MnevoError(message: "Settings memory fixture did not load its limit field")
            }
            limit.stringValue = "5000"
            closed = controller.settingsWindow
            controller.settingsWindow?.close()
        }
        guard controller.settingsWindow == nil else {
            throw MnevoError(message: "Closing Settings retained its window controller")
        }
        _ = pump(until: { false }, timeout: 0.05)
        guard closed == nil else {
            throw MnevoError(message: "Closed Settings was not deallocated")
        }
        autoreleasepool { controller.openSettings(nil) }
        controller.settingsWindow?.selectStorageTab()
        guard let reopened = controller.settingsWindow?.window?.contentView,
            findLimit(in: reopened)?.stringValue == "25", controller.settings.fontSize == 17
        else {
            throw MnevoError(
                message: "Reopened Settings lost saved preferences or kept an unapplied limit draft"
            )
        }
        guard controller.beginStorageWork("Test maintenance") else {
            throw MnevoError(message: "Storage memory fixture could not begin maintenance")
        }
        controller.settingsWindow?.close()
        controller.openSettings(nil)
        controller.settingsWindow?.selectStorageTab()
        guard let busy = controller.settingsWindow?.window?.contentView,
            findLimit(in: busy)?.isEnabled == false
        else {
            throw MnevoError(
                message: "Reopened Settings enabled storage controls during pending maintenance")
        }
        controller.finishStorageWork()
    }
}
