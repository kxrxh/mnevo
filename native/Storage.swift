import Foundation

struct Entry: Decodable {
    let id: Int64
    let title: String
    let kind: String
    let raw_bytes: Int64
    let stored_bytes: Int64
    var has_thumbnail: Bool = false
}
struct HistoryPage: Decodable { let entries: [Entry]; let has_more: Bool }
struct Representation: Decodable { let item: UInt32; let kind: String }
struct PreviewInfo: Decodable { let kind: String; let detail: String }
struct Statistics: Decodable { let count: Int64; let raw_bytes: Int64; let stored_bytes: Int64 }
struct StorageUsage {
    let count: Int64
    let rawBytes: Int64
    let storedBytes: Int64
    let diskBytes: Int64
}
private struct PrunePlan: Decodable { let delete_count: Int64 }
private struct PruneResult: Decodable { let deleted_count: Int64 }

// All access is confined to the application's one storage queue.
final class Storage {
    private let handle: UnsafeMutableRawPointer
    let path: String
    private(set) var historyLimit = 0
    init(path: String) throws {
        guard let handle = ck_open(path) else { throw ClipError(message: String(cString: ck_error())) }
        self.handle = handle
        self.path = path
    }
    deinit { ck_close(handle) }
    private func require(_ ok: Bool) throws {
        guard ok else { throw ClipError(message: String(cString: ck_error())) }
    }
    func removalsForLimit(_ limit: Int) throws -> Int64 {
        try json("prune-plan", id: Int64(limit), as: PrunePlan.self).delete_count
    }
    @discardableResult func setHistoryLimit(_ limit: Int) throws -> Int64 {
        let result = try json("prune", id: Int64(limit), as: PruneResult.self)
        historyLimit = limit
        return result.deleted_count
    }
    func compact() throws {
        let _: [String: Bool] = try json("compact", as: [String: Bool].self)
    }
    func usage() throws -> StorageUsage {
        let stats = try json("stats", as: Statistics.self)
        var diskBytes: Int64 = 0
        if path != ":memory:" {
            for suffix in ["", "-wal", "-shm"] {
                let file = path + suffix
                if FileManager.default.fileExists(atPath: file) {
                    let values = try URL(fileURLWithPath: file).resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                    diskBytes += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                }
            }
        }
        return StorageUsage(count: stats.count, rawBytes: stats.raw_bytes, storedBytes: stats.stored_bytes, diskBytes: diskBytes)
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
        if historyLimit > 0 {
            let _: PruneResult = try json("prune", id: Int64(historyLimit), as: PruneResult.self)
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
