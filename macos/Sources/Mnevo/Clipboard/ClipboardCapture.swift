import Foundation

struct ClipboardFormat {
    let item: UInt32
    let kind: String
    let data: Data
}

struct ClipboardCapture {
    let title: String
    let kind: String
    let formats: [ClipboardFormat]
    var thumbnail: Data? = nil
    var preview: Data? = nil
    var previewKind: String = "text"
    var detail: String = ""
}
