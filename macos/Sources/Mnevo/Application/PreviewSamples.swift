import AppKit

enum PreviewSamples {
    static func save(to storage: Storage) throws {
        let example = ClipboardCapture(
            title: "Weekend plans — book a table for Friday", kind: "Rich text",
            formats: [
                ClipboardFormat(
                    item: 0, kind: "public.utf8-plain-text",
                    data: Data("Weekend plans — book a table for Friday".utf8)),
                ClipboardFormat(
                    item: 0, kind: "public.rtf", data: Data("{\\rtf1 Weekend plans}".utf8)),
            ])
        try storage.save(example)

        for title in [
            "https://github.com/kxrxh/mnevo", "A small idea for tomorrow",
            "file:///Users/you/Documents/notes.pdf",
        ] {
            let kind =
                title.hasPrefix("file:") ? "public.file-url" : "public.utf8-plain-text"
            try storage.save(
                ClipboardCapture(
                    title: title, kind: kind == "public.file-url" ? "Files" : "Text",
                    formats: [ClipboardFormat(item: 0, kind: kind, data: Data(title.utf8))])
            )
        }

        try saveImageSample(to: storage)
        if let image = try storage.page(query: "").entries.first(where: { $0.kind == "Image" }) {
            try storage.rename(image.id, name: "Reference diagram")
        }
    }

    private static func saveImageSample(to storage: Storage) throws {
        if let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 144, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let pixels = bitmap.bitmapData
        {
            for y in 0..<144 {
                for x in 0..<256 {
                    let offset = y * bitmap.bytesPerRow + x * 4
                    let card = x > 28 && x < 228 && y > 20 && y < 124
                    let line =
                        card && x < 194 && x > 48
                        && ((y > 46 && y < 53) || (y > 68 && y < 73) || (y > 87 && y < 92))
                    pixels[offset] = line ? 211 : card ? 42 : 24
                    pixels[offset + 1] = line ? 221 : card ? 61 : 31
                    pixels[offset + 2] = line ? 237 : card ? 94 : 47
                    pixels[offset + 3] = 255
                }
            }
            if let png = bitmap.representation(using: .png, properties: [:]) {
                var image = ClipboardCapture(
                    title: "Example image", kind: "Image",
                    formats: [ClipboardFormat(item: 0, kind: "public.png", data: png)])
                image.thumbnail = png
                image.preview = png
                image.previewKind = "image"
                image.detail = "256 × 144 · Example image"
                try storage.save(image)
            }
        }
    }
}
