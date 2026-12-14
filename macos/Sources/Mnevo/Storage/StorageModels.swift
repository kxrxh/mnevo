import Foundation

// History lists carry metadata; original format bytes are loaded only when needed.
struct HistoryEntry: Decodable {
    let id: Int64
    let title: String
    let kind: String
    let rawBytes: Int64
    let storedBytes: Int64
    var hasThumbnail: Bool = false
    var pinned: Bool = false
    var customTitle: String?
}

struct HistoryCursor: Codable, Equatable {
    let pinned: Bool
    let id: Int64
}

struct HistoryPage: Decodable {
    let entries: [HistoryEntry]
    let hasMore: Bool
    var nextCursor: HistoryCursor?
}

struct Representation: Decodable {
    let item: UInt32
    let kind: String
}

struct PreviewInfo: Decodable {
    let kind: String
    let detail: String
}

struct Statistics: Decodable {
    let count: Int64
    let rawBytes: Int64
    let storedBytes: Int64
    let unpinnedBytes: Int64
}

struct StorageUsage {
    let count: Int64
    let rawBytes: Int64
    let storedBytes: Int64
    let unpinnedBytes: Int64
    let diskBytes: Int64
}
