import AppKit
import XCTest

@testable import Mnevo

final class HistoryWindowTests: AppKitTestCase {
    func testFooterButtonsFitBesideStatusAtMinimumWidth() throws {
        let controller = AppDelegate()
        controller.settings.popupWidth = 420
        controller.setupWindow()
        defer { controller.panel.close() }
        controller.resultsReady = true
        controller.hasMore = true
        controller.updateHistoryStatus()
        controller.message.stringValue = "Return to copy · ⌘V to paste"
        let content = try XCTUnwrap(controller.panel.contentView)
        content.layoutSubtreeIfNeeded()
        let clear = try XCTUnwrap(controller.clearButton)
        for button in [clear, controller.newest, controller.older] {
            XCTAssertNotNil(button.image)
            XCTAssertEqual(button.accessibilityLabel(), button.title)
            XCTAssertFalse(button.isHiddenOrHasHiddenAncestor)
            XCTAssertTrue(content.bounds.contains(button.convert(button.bounds, to: content)))
        }
        XCTAssertEqual(
            clear.superview?.frame.width ?? 0, clear.frame.width, accuracy: 1)
        XCTAssertFalse(controller.newest.isEnabled)
        XCTAssertTrue(controller.older.isEnabled)
        XCTAssertGreaterThanOrEqual(
            controller.message.frame.width + 1, controller.message.intrinsicContentSize.width)
        controller.hasMore = false
        controller.refreshHistoryControls()
        XCTAssertTrue(controller.older.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(clear.isHiddenOrHasHiddenAncestor)
    }

    func testHistoryLayout() throws {
        let controller = AppDelegate()
        controller.setupWindow()
        defer { controller.panel.close() }
        controller.rows = [
            HistoryEntry(
                id: 1, title: "Synthetic title", kind: "Text", rawBytes: 1000, storedBytes: 100)
        ]
        controller.table.reloadData()
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        try require(
            controller.search.frame.width > 300, "search field must be usable at default width")
        try require(
            controller.table.enclosingScrollView?.frame.height ?? 0 >= 120,
            "history list needs visible space")
        try require(controller.table.numberOfRows == 1, "history rows must reach the native table")
    }

    func testEmptyHistoryAndPreviewGeometry() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer {
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        controller.panel.orderFront(nil)
        controller.reload(immediate: true)
        try require(
            pump(until: { controller.resultsReady }, timeout: 5), "Empty history did not load")
        let content = try XCTUnwrap(controller.panel.contentView)
        content.layoutSubtreeIfNeeded()
        let frame = controller.emptyLabel.convert(controller.emptyLabel.bounds, to: content)
        let label = controller.emptyLabel.alignmentRect(forFrame: frame)
        XCTAssertGreaterThanOrEqual(label.minX, 14)
        XCTAssertLessThanOrEqual(label.maxX, content.bounds.width - 14)
        XCTAssertLessThanOrEqual(controller.panel.frame.height, 160)

        let pane = PreviewPane()
        defer { pane.dismiss() }
        let entry = HistoryEntry(
            id: 1, title: "Screenshot", kind: "Image", rawBytes: 51_000, storedBytes: 51_000)
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1104, pixelsHigh: 458,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let bytes = bitmap.representation(using: .png, properties: [:])!
        for (info, payload) in [
            (PreviewInfo(kind: "image", detail: "Mnevo · 1104 × 458"), bytes),
            (
                PreviewInfo(kind: "text", detail: String(repeating: "/long-file-name", count: 100)),
                Data("Text preview".utf8)
            ),
        ] {
            pane.show(entry: entry, info: info, bytes: payload, beside: controller.panel)
            pane.contentView?.layoutSubtreeIfNeeded()
            XCTAssertTrue(
                pane.frame.width <= 400.5, "Preview expands to content width: \(pane.frame.size)")
            XCTAssertTrue(
                pane.frame.height >= pane.frame.width * 1.2,
                "Preview becomes landscape beside short history: \(pane.frame.size)")
            XCTAssertTrue(
                pane.details.frame.minY <= 10,
                "Preview footer keeps excessive bottom padding: \(pane.details.frame)")
            if info.kind == "image" {
                let twoLines = NSLayoutManager().defaultLineHeight(for: pane.details.font!) * 2
                XCTAssertTrue(
                    pane.details.frame.height <= twoLines + 4,
                    "Two-line preview metadata reserves empty footer space: \(pane.details.frame)")
                XCTAssertTrue(
                    pane.frame.height <= 480.5,
                    "Wide-image preview retains unnecessary empty height: \(pane.frame.size)")
            }
            if let screen = controller.panel.screen?.visibleFrame {
                XCTAssertTrue(
                    screen.insetBy(dx: 7, dy: 7).contains(pane.frame),
                    "Preview leaves the visible screen: \(pane.frame)")
            }
        }
        let portrait = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 1024,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        pane.show(
            entry: entry, info: PreviewInfo(kind: "image", detail: "512 × 1024"),
            bytes: portrait.representation(using: .png, properties: [:])!, beside: controller.panel)
        if let screen = controller.panel.screen?.visibleFrame {
            XCTAssertTrue(
                pane.frame.height >= min(800, screen.height - 16),
                "Tall image preview lost its usable image height: \(pane.frame.size)")
            XCTAssertTrue(
                screen.insetBy(dx: 7, dy: 7).contains(pane.frame),
                "Tall preview leaves the visible screen")
        }
        controller.previewPane = pane
        controller.openSettings(nil)
        XCTAssertTrue(
            !controller.panel.isVisible && !pane.isVisible && controller.previewPane == nil,
            "Floating history or preview obscures Settings")
        XCTAssertTrue(controller.settingsWindow?.window?.isVisible == true, "Settings did not open")
    }
}
