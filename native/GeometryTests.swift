import AppKit

func runPointerGeometryTests() throws {
    let cases: [(String, NSPoint, NSSize, NSRect, NSRect)] = [
        ("interior", NSPoint(x: 200, y: 800), NSSize(width: 520, height: 640),
         NSRect(x: 0, y: 0, width: 1440, height: 900), NSRect(x: 200, y: 160, width: 520, height: 640)),
        ("bottom and right edges", NSPoint(x: 1435, y: 10), NSSize(width: 520, height: 640),
         NSRect(x: 0, y: 0, width: 1440, height: 900), NSRect(x: 912, y: 8, width: 520, height: 640)),
        ("top and left edges", NSPoint(x: -30, y: 950), NSSize(width: 520, height: 640),
         NSRect(x: 0, y: 0, width: 1440, height: 900), NSRect(x: 8, y: 252, width: 520, height: 640)),
        ("negative-origin display", NSPoint(x: -1800, y: 1000), NSSize(width: 520, height: 640),
         NSRect(x: -1920, y: 80, width: 1920, height: 1080), NSRect(x: -1800, y: 360, width: 520, height: 640)),
        ("vertically stacked display", NSPoint(x: 300, y: 1900), NSSize(width: 520, height: 640),
         NSRect(x: 200, y: 1200, width: 1600, height: 900), NSRect(x: 300, y: 1260, width: 520, height: 640)),
        ("oversized window", NSPoint(x: 300, y: -400), NSSize(width: 720, height: 640),
         NSRect(x: 100, y: -800, width: 640, height: 480), NSRect(x: 108, y: -792, width: 624, height: 464))
    ]
    var failures: [String] = []
    for (name, point, size, screen, expected) in cases {
        let actual = HistoryPanel.frame(at: point, size: size, within: screen)
        if actual != expected { failures.append("\(name): expected \(expected), found \(actual)") }
    }
    if !failures.isEmpty {
        throw NSError(domain: "Mnevo.PointerGeometryTests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: "; ")])
    }
    print("PASS: pointer frame anchors and clamps across edges, offset displays and oversized windows")
}

func runPopupGeometryTests() throws {
    var failures: [String] = []
    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { failures.append(message) }
    }
    func settle() {
        let deadline = Date().addingTimeInterval(0.1)
        while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: deadline) }
    }
    let controller = App()
    controller.storage = try Storage(path: ":memory:")
    controller.setupWindow()
    defer { controller.settingsWindow?.close(); controller.panel.close() }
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
        check(label.minX >= 14 && label.maxX <= content.bounds.width - 14,
              "Empty message lacks horizontal padding: \(label)")
        check(controller.panel.frame.height <= 160,
              "Empty history retains a large blank area: \(controller.panel.frame.size)")
    }

    let pane = PreviewPane()
    defer { pane.dismiss() }
    let entry = Entry(id: 1, title: "Screenshot", kind: "Image", raw_bytes: 51_000, stored_bytes: 51_000)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1104, pixelsHigh: 458,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let bytes = bitmap.representation(using: .png, properties: [:])!
    for (info, payload) in [
        (PreviewInfo(kind: "image", detail: "Mnevo · 1104 × 458"), bytes),
        (PreviewInfo(kind: "text", detail: String(repeating: "/long-file-name", count: 100)), Data("Text preview".utf8))
    ] {
        pane.show(entry: entry, info: info, bytes: payload, beside: controller.panel)
        settle()
        pane.contentView?.layoutSubtreeIfNeeded()
        check(pane.frame.width <= 400.5, "Preview expands to content width: \(pane.frame.size)")
        check(pane.frame.height >= pane.frame.width * 1.2, "Preview becomes landscape beside short history: \(pane.frame.size)")
        check(pane.details.frame.minY <= 10, "Preview footer keeps excessive bottom padding: \(pane.details.frame)")
        if info.kind == "image" {
            let twoLines = NSLayoutManager().defaultLineHeight(for: pane.details.font!) * 2
            check(pane.details.frame.height <= twoLines + 4, "Two-line preview metadata reserves empty footer space: \(pane.details.frame)")
            check(pane.frame.height <= 480.5, "Wide-image preview retains unnecessary empty height: \(pane.frame.size)")
        }
        if let screen = controller.panel.screen?.visibleFrame {
            check(screen.insetBy(dx: 7, dy: 7).contains(pane.frame), "Preview leaves the visible screen: \(pane.frame)")
        }
    }
    let portrait = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 1024,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    pane.show(entry: entry, info: PreviewInfo(kind: "image", detail: "512 × 1024"),
              bytes: portrait.representation(using: .png, properties: [:])!, beside: controller.panel)
    settle()
    if let screen = controller.panel.screen?.visibleFrame {
        check(pane.frame.height >= min(800, screen.height - 16), "Tall image preview lost its usable image height: \(pane.frame.size)")
        check(screen.insetBy(dx: 7, dy: 7).contains(pane.frame), "Tall preview leaves the visible screen")
    }
    controller.previewPane = pane
    controller.openSettings(nil)
    settle()
    check(!controller.panel.isVisible && !pane.isVisible && controller.previewPane == nil,
          "Floating history or preview obscures Settings")
    check(controller.settingsWindow?.window?.isVisible == true, "Settings did not open")
    if !failures.isEmpty { throw ClipError(message: failures.joined(separator: "; ")) }
    print("PASS: compact padded empty state, bounded portrait image/text previews, and unobscured Settings")
}
