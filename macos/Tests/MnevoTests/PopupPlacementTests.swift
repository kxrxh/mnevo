import AppKit
import XCTest

@testable import Mnevo

final class PopupPlacementTests: AppKitTestCase {
    func testPointerClampingAcrossDisplays() throws {
        let cases: [(String, NSPoint, NSSize, NSRect, NSRect)] = [
            (
                "interior", NSPoint(x: 200, y: 800), NSSize(width: 520, height: 640),
                NSRect(x: 0, y: 0, width: 1440, height: 900),
                NSRect(x: 200, y: 160, width: 520, height: 640)
            ),
            (
                "bottom and right edges", NSPoint(x: 1435, y: 10), NSSize(width: 520, height: 640),
                NSRect(x: 0, y: 0, width: 1440, height: 900),
                NSRect(x: 912, y: 8, width: 520, height: 640)
            ),
            (
                "top and left edges", NSPoint(x: -30, y: 950), NSSize(width: 520, height: 640),
                NSRect(x: 0, y: 0, width: 1440, height: 900),
                NSRect(x: 8, y: 252, width: 520, height: 640)
            ),
            (
                "negative-origin display", NSPoint(x: -1800, y: 1000),
                NSSize(width: 520, height: 640),
                NSRect(x: -1920, y: 80, width: 1920, height: 1080),
                NSRect(x: -1800, y: 360, width: 520, height: 640)
            ),
            (
                "vertically stacked display", NSPoint(x: 300, y: 1900),
                NSSize(width: 520, height: 640),
                NSRect(x: 200, y: 1200, width: 1600, height: 900),
                NSRect(x: 300, y: 1260, width: 520, height: 640)
            ),
            (
                "oversized window", NSPoint(x: 300, y: -400), NSSize(width: 720, height: 640),
                NSRect(x: 100, y: -800, width: 640, height: 480),
                NSRect(x: 108, y: -792, width: 624, height: 464)
            ),
        ]
        var failures: [String] = []
        for (name, point, size, screen, expected) in cases {
            let actual = HistoryPanel.frame(at: point, size: size, within: screen)
            if actual != expected {
                failures.append("\(name): expected \(expected), found \(actual)")
            }
        }
        if !failures.isEmpty {
            throw NSError(
                domain: "Mnevo.PointerGeometryTests", code: 1,
                userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: "; ")])
        }
    }

    func testPointerAnchorSurvivesAsyncResize() throws {
        guard let screen = NSScreen.main else {
            throw MnevoError(message: "Pointer placement requires a screen")
        }
        let visible = screen.visibleFrame
        let point = NSPoint(x: visible.minX + 40, y: visible.minY + 220)
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer { controller.panel.close() }
        func waitForRows(_ count: Int) throws {
            try require(
                pump(
                    until: { controller.resultsReady || controller.historyLoadFailed }, timeout: 5),
                "Timed out waiting for \(count) history rows")
            try require(
                !controller.historyLoadFailed,
                controller.message.toolTip ?? "History failed to load")
            try require(
                controller.rows.count == count,
                "Expected \(count) rows, found \(controller.rows.count)")
        }
        controller.showHistory(at: point)
        try waitForRows(0)
        guard
            abs(controller.panel.frame.minX - point.x) <= 1
                && abs(controller.panel.frame.maxY - point.y) <= 1
        else {
            throw MnevoError(
                message:
                    "The first history result moved the popup away from its requested pointer position: \(controller.panel.frame)"
            )
        }
        for index in 0..<30 {
            let text = "Pointer placement entry \(index)"
            try controller.storage.save(
                ClipboardCapture(
                    title: text, kind: "Text",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))
                    ]))
        }
        controller.reload(immediate: true)
        try waitForRows(30)
        guard visible.insetBy(dx: 7, dy: 7).contains(controller.panel.frame) else {
            throw MnevoError(
                message:
                    "History growth moved the pointer popup outside the visible screen: \(controller.panel.frame)"
            )
        }
    }
}
