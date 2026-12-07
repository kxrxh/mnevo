import Foundation

struct Entry: Decodable {
    let id: Int64
    let title: String
    let kind: String
    let raw_bytes: Int64
    let stored_bytes: Int64
    var has_thumbnail: Bool = false
}
struct Representation: Decodable { let item: UInt32; let kind: String }
struct PreviewInfo: Decodable { let kind: String; let detail: String }
struct Statistics: Decodable { let count: Int64; let raw_bytes: Int64; let stored_bytes: Int64 }

// All access is confined to the application's one storage queue.
final class Storage {
    private let handle: UnsafeMutableRawPointer
    init(path: String) throws {
        guard let handle = ck_open(path) else { throw ClipError(message: String(cString: ck_error())) }
        self.handle = handle
    }
    deinit { ck_close(handle) }
    private func require(_ ok: Bool) throws {
        guard ok else { throw ClipError(message: String(cString: ck_error())) }
    }
    func save(_ capture: Capture) throws {
        try require(ck_begin(handle, capture.title, capture.kind) == 1)
        do {
            for format in capture.formats {
                let result = format.data.withUnsafeBytes { bytes in
                    ck_add(handle, format.item, format.kind, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }
            if let thumbnail = capture.thumbnail {
                let result = thumbnail.withUnsafeBytes { bytes in
                    ck_set_thumbnail(handle, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }
            if let preview = capture.preview {
                let result = preview.withUnsafeBytes { bytes in
                    ck_set_preview(handle, capture.previewKind, capture.detail, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }
            try require(ck_commit(handle) > 0)
        } catch {
            _ = ck_abort(handle)
            throw error
        }
    }
    func json<T: Decodable>(_ op: String, id: Int64 = 0, query: String = "", as: T.Type) throws -> T {
        guard let pointer = ck_json(handle, op, id, query) else { throw ClipError(message: String(cString: ck_error())) }
        defer { ck_string_free(pointer) }
        let data = Data(bytes: pointer, count: strlen(pointer))
        return try JSONDecoder().decode(T.self, from: data)
    }
    func data(_ id: Int64, item: UInt32, kind: String) throws -> Data {
        var size = 0
        guard let bytes = ck_read(handle, id, item, kind, &size) else { throw ClipError(message: String(cString: ck_error())) }
        return Data(bytesNoCopy: bytes, count: size, deallocator: .custom { p, count in
            ck_bytes_free(p.assumingMemoryBound(to: UInt8.self), count)
        })
    }
    func load(_ id: Int64) throws -> [ClipFormat] {
        let reps = try json("representations", id: id, as: [Representation].self)
        return try reps.map { rep in
            ClipFormat(item: rep.item, kind: rep.kind, data: try data(id, item: rep.item, kind: rep.kind))
        }
    }
}
