import AppKit
import XCTest

@testable import Mnevo

final class ClipboardTests: AppKitTestCase {
    func testCapturePreservesUTF16OnlyText() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let content = "mémoire 🧠 UTF16"
        for (type, encoding) in [
            ("public.utf16-plain-text", String.Encoding.utf16LittleEndian),
            ("public.utf16-external-plain-text", String.Encoding.utf16),
        ] {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setData(content.data(using: encoding)!, forType: NSPasteboard.PasteboardType(type))
            board.writeObjects([item])
            guard let saved = try capture(named: board.name) else {
                throw MnevoError(message: "UTF16-only text was not captured")
            }
            try restore(saved.formats, to: board)
            try require(board.string(forType: .string) == content, "UTF16 text changed on paste")
        }
    }

    func testHTMLPlainTextPastePreservesContentBeyondPreviewLimit() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let html = Data(
            ("<p>" + String(repeating: "a", count: 70_000) + " END-OF-CONTENT</p>").utf8)
        let item = NSPasteboardItem()
        item.setData(html, forType: .html)
        board.writeObjects([item])
        guard let snapshot = try capture(named: board.name) else {
            throw MnevoError(message: "HTML-only clipboard was not captured")
        }

        try restore(snapshot.formats, to: board)
        let pasted = board.string(forType: .string) ?? ""
        try require(
            pasted.filter { $0 == "a" }.count == 70_000, "Plain-text paste lost HTML content")
        try require(pasted.contains("END-OF-CONTENT"), "Plain-text paste lost the end of the clip")
        try require(board.data(forType: .html) == html, "Original HTML must remain unchanged")
        let previewCount = snapshot.preview?.count ?? 0
        try require(
            (1...(64 * 1024)).contains(previewCount),
            "Complete paste text must not enlarge the display preview")
    }

    func testCaptureAndRestoreSupportedFormats() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = NSPasteboardItem()
        first.setData(Data("hello orchard".utf8), forType: .string)
        first.setData(Data("{\\rtf1\\b Bold}".utf8), forType: .rtf)
        first.setData(Data("<b>Bold</b>".utf8), forType: .html)
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aO1sAAAAASUVORK5CYII="
        )!
        let image = NSPasteboardItem()
        image.setData(png, forType: .png)
        let file = NSPasteboardItem()
        file.setData(Data("file:///tmp/a%20b".utf8), forType: .fileURL)
        board.writeObjects([first, image, file])
        let snapshot = try capture(named: board.name)
        guard let snapshot else {
            throw NSError(
                domain: "Test", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "FAIL: supported mixed clipboard was not captured"
                ])
        }
        try require(snapshot.formats.count == 5, "all supported formats must survive")
        try require(snapshot.thumbnail != nil, "image capture should create a bounded thumbnail")
        try require(
            snapshot.preview != nil && snapshot.previewKind == "image",
            "image capture needs a separate display-sized hover preview")
        board.clearContents()
        try restore(snapshot.formats, to: board)
        let items = board.pasteboardItems ?? []
        try require(items.count == 3, "file/image item boundaries must survive")
        try require(items[0].data(forType: .rtf) == Data("{\\rtf1\\b Bold}".utf8))
        try require(items[1].data(forType: .png) == png)
        try require(items[2].data(forType: .fileURL) == Data("file:///tmp/a%20b".utf8))
        board.clearContents()
        guard
            let large = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 2048, pixelsHigh: 1024, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0), let pixels = large.bitmapData
        else { throw MnevoError(message: "Cannot create image fixture") }
        pixels.initialize(repeating: 200, count: large.bytesPerRow * large.pixelsHigh)
        guard let encoded = large.representation(using: .png, properties: [:]) else {
            throw MnevoError(message: "Cannot encode image fixture")
        }
        let original = NSPasteboardItem()
        original.setData(encoded, forType: .png)
        board.writeObjects([original])
        let captured = try capture(named: board.name)
        guard let captured, let preview = captured.preview,
            let bitmap = NSBitmapImageRep(data: preview), let thumbnail = captured.thumbnail,
            let small = NSBitmapImageRep(data: thumbnail)
        else { throw MnevoError(message: "Missing scaled image preview") }
        try require(bitmap.pixelsWide == 1024 && bitmap.pixelsHigh == 512)
        try require(small.pixelsWide <= 256 && small.pixelsHigh <= 256)
        try require(
            captured.formats.first?.data == encoded, "preview scaling must preserve the original")

        for marker in [
            "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
        ] {
            board.clearContents()
            let secret = NSPasteboardItem()
            secret.setString("secret", forType: .string)
            secret.setData(Data(), forType: NSPasteboard.PasteboardType(marker))
            board.writeObjects([secret])
            let ignored = try capture(named: board.name)
            try require(ignored == nil, "secret/transient clip must be skipped")
        }
        for (type, bytes, expected) in [
            (
                NSPasteboard.PasteboardType.rtf,
                Data("{\\rtf1\\ansi\\b Orchard\\b0  and tea}".utf8), "Orchard"
            ),
            (
                NSPasteboard.PasteboardType.html, Data("<p><b>Orchard</b> &amp; tea</p>".utf8),
                "Orchard & tea"
            ),
        ] {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setData(bytes, forType: type)
            board.writeObjects([item])
            let rich = try capture(named: board.name)
            try require(
                rich?.title.contains(expected) == true, "rich-only clips need readable titles")
            try require(
                rich?.formats.contains(where: { $0.kind == "public.utf8-plain-text" }) == true,
                "derived text must be indexed")
            try require(
                rich?.formats.first(where: { $0.kind == type.rawValue })?.data == bytes,
                "original formatting must survive extraction")
        }
        board.clearContents()
        let unsupported = NSPasteboardItem()
        unsupported.setData(
            Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("com.apple.webarchive"))
        board.writeObjects([unsupported])
        let ignored = try capture(named: board.name)
        try require(ignored == nil)
    }
}
