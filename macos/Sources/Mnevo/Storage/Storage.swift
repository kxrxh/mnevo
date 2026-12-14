import Foundation
import MnevoCore

private struct PrunePlan: Decodable {
    let deleteCount: Int64
}

private struct PruneResult: Decodable {
    let deletedCount: Int64
}

// All access is confined to the application's one storage queue.
final class Storage {
    // MARK: - Connection lifetime

    private let handle: UnsafeMutableRawPointer
    let path: String
    private(set) var historyLimit = 0

    init(path: String) throws {
        guard let handle = ck_open(path) else {
            throw MnevoError(message: String(cString: ck_error()))
        }
        self.handle = handle
        self.path = path
    }

    deinit { ck_close(handle) }

    // MARK: - Retention and disk usage

    func removalsForLimit(_ limit: Int) throws -> Int64 {
        try json("prune-plan", id: Int64(limit), as: PrunePlan.self).deleteCount
    }

    // Already accepted preferences must also apply to the next capture if startup pruning fails.
    func restoreHistoryLimit(_ limit: Int) throws {
        if limit >= 0 { historyLimit = limit }
        try setHistoryLimit(limit)
    }

    @discardableResult func setHistoryLimit(_ limit: Int) throws -> Int64 {
        let result = try json("prune", id: Int64(limit), as: PruneResult.self)
        historyLimit = limit
        return result.deletedCount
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
                    let values = try URL(fileURLWithPath: file).resourceValues(forKeys: [
                        .totalFileAllocatedSizeKey, .fileSizeKey,
                    ])
                    diskBytes += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                }
            }
        }
        return StorageUsage(
            count: stats.count, rawBytes: stats.rawBytes, storedBytes: stats.storedBytes,
            diskBytes: diskBytes)
    }

    // MARK: - Paged history and saved snippets

    func page(query: String, before: HistoryCursor? = nil) throws -> HistoryPage {
        struct Request: Encodable {
            let query: String
            let before: HistoryCursor?
        }
        let bytes = try JSONEncoder().encode(Request(query: query, before: before))
        return try json("page", query: String(decoding: bytes, as: UTF8.self), as: HistoryPage.self)
    }

    func setPinned(_ id: Int64, pinned: Bool) throws {
        let _: [String: String] = try json(
            pinned ? "pin" : "unpin-with-limit", id: id, query: String(historyLimit),
            as: [String: String].self)
    }

    func rename(_ id: Int64, name: String) throws {
        let _: [String: String] = try json("rename", id: id, query: name, as: [String: String].self)
    }

    // MARK: - Capture transaction

    func save(_ capture: ClipboardCapture) throws {
        try require(ck_begin(handle, capture.title, capture.kind) == 1)

        do {
            for format in capture.formats {
                let result = format.data.withUnsafeBytes { bytes in
                    ck_add(
                        handle, format.item, format.kind,
                        bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }

            if let thumbnail = capture.thumbnail {
                let result = thumbnail.withUnsafeBytes { bytes in
                    ck_set_thumbnail(
                        handle, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }

            if let preview = capture.preview {
                let result = preview.withUnsafeBytes { bytes in
                    ck_set_preview(
                        handle, capture.previewKind, capture.detail,
                        bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
                }
                try require(result == 1)
            }

            try require(ck_commit_with_limit(handle, Int64(historyLimit)) > 0)
        } catch {
            _ = ck_abort(handle)
            throw error
        }
    }

    // MARK: - Readback and C buffer ownership

    func json<T: Decodable>(_ operation: String, id: Int64 = 0, query: String = "", as: T.Type)
        throws -> T
    {
        guard let pointer = ck_json(handle, operation, id, query) else {
            throw MnevoError(message: String(cString: ck_error()))
        }
        defer { ck_string_free(pointer) }
        let data = Data(bytes: pointer, count: strlen(pointer))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    func data(_ id: Int64, item: UInt32, kind: String) throws -> Data {
        var size = 0
        guard let bytes = ck_read(handle, id, item, kind, &size) else {
            throw MnevoError(message: String(cString: ck_error()))
        }
        // Data releases the original Rust allocation instead of copying a large payload.
        return Data(
            bytesNoCopy: bytes, count: size,
            deallocator: .custom { pointer, byteCount in
                ck_bytes_free(pointer.assumingMemoryBound(to: UInt8.self), byteCount)
            })
    }

    func load(_ id: Int64) throws -> [ClipboardFormat] {
        let representations = try json("representations", id: id, as: [Representation].self)
        return try representations.map { representation in
            ClipboardFormat(
                item: representation.item, kind: representation.kind,
                data: try data(id, item: representation.item, kind: representation.kind))
        }
    }

    // MARK: - Core error conversion

    private func require(_ ok: Bool) throws {
        guard ok else {
            throw MnevoError(
                message: String(cString: ck_error()), retryable: ck_error_retryable() != 0)
        }
    }
}
