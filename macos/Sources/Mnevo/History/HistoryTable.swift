import AppKit

final class HistoryTable: NSTableView {
    var shortcutHandler: ((NSEvent) -> Bool)?
    var copySelection: (() -> Void)?
    var deleteSelection: (() -> Void)?
    var previewSelection: (() -> Void)?
    var hover: ((Int?) -> Void)?
    var didScroll: (() -> Void)?
    var rowMenu: ((Int) -> NSMenu?)?

    // MARK: - Pointer and scroll events

    override func scrollWheel(with event: NSEvent) {
        didScroll?()
        super.scrollWheel(with: event)
    }

    private var hoverTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(tracking)
        hoverTracking = tracking
        super.updateTrackingAreas()
    }

    override func mouseMoved(with event: NSEvent) {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        hover?(row >= 0 ? row : nil)
    }

    override func mouseExited(with event: NSEvent) { hover?(nil) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard isEnabled, row >= 0 else { return nil }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        window?.makeFirstResponder(self)
        return rowMenu?(row)
    }

    // MARK: - Keyboard events

    override func keyDown(with event: NSEvent) {
        if shortcutHandler?(event) == true { return }

        if event.keyCode == 36 {
            copySelection?()
        } else if event.keyCode == 124 {
            previewSelection?()
        } else if event.keyCode == 53 {
            window?.orderOut(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
