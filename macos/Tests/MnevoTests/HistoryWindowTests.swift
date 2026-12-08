import AppKit
import XCTest

@testable import Mnevo

final class HistoryWindowTests: AppKitTestCase {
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
        controller.panel.close()
    }

    func testEmptyHistoryAndPreviewGeometry() throws {
        var failures: [String] = []
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append(message) }
        }
        func settle() {
            let deadline = Date().addingTimeInterval(0.1)
            while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: deadline) }
        }
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer {
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        controller.panel.orderFront(nil)
        controller.reload(immediate: true)
        let deadline = Date().addingTimeInterval(1)
        while !controller.resultsReady && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        settle()
        check(controller.resultsReady, "Empty history did not load")
        controller.panel.contentView?.layoutSubtreeIfNeeded()
        if let content = controller.panel.contentView {
            let frame = controller.emptyLabel.convert(controller.emptyLabel.bounds, to: content)
            let label = controller.emptyLabel.alignmentRect(forFrame: frame)
            check(
                label.minX >= 14 && label.maxX <= content.bounds.width - 14,
                "Empty message lacks horizontal padding: \(label)")
            check(
                controller.panel.frame.height <= 160,
                "Empty history retains a large blank area: \(controller.panel.frame.size)")
        }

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
            settle()
            pane.contentView?.layoutSubtreeIfNeeded()
            check(pane.frame.width <= 400.5, "Preview expands to content width: \(pane.frame.size)")
            check(
                pane.frame.height >= pane.frame.width * 1.2,
                "Preview becomes landscape beside short history: \(pane.frame.size)")
            check(
                pane.details.frame.minY <= 10,
                "Preview footer keeps excessive bottom padding: \(pane.details.frame)")
            if info.kind == "image" {
                let twoLines = NSLayoutManager().defaultLineHeight(for: pane.details.font!) * 2
                check(
                    pane.details.frame.height <= twoLines + 4,
                    "Two-line preview metadata reserves empty footer space: \(pane.details.frame)")
                check(
                    pane.frame.height <= 480.5,
                    "Wide-image preview retains unnecessary empty height: \(pane.frame.size)")
            }
            if let screen = controller.panel.screen?.visibleFrame {
                check(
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
        settle()
        if let screen = controller.panel.screen?.visibleFrame {
            check(
                pane.frame.height >= min(800, screen.height - 16),
                "Tall image preview lost its usable image height: \(pane.frame.size)")
            check(
                screen.insetBy(dx: 7, dy: 7).contains(pane.frame),
                "Tall preview leaves the visible screen")
        }
        controller.previewPane = pane
        controller.openSettings(nil)
        settle()
        check(
            !controller.panel.isVisible && !pane.isVisible && controller.previewPane == nil,
            "Floating history or preview obscures Settings")
        check(controller.settingsWindow?.window?.isVisible == true, "Settings did not open")
        if !failures.isEmpty { throw MnevoError(message: failures.joined(separator: "; ")) }
    }
}
