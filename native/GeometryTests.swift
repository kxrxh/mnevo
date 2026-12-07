import AppKit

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
        let label = controller.emptyLabel.alignmentRect(forFrame: controller.emptyLabel.frame)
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
        if let screen = controller.panel.screen?.visibleFrame {
            check(screen.insetBy(dx: 7, dy: 7).contains(pane.frame), "Preview leaves the visible screen: \(pane.frame)")
        }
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
