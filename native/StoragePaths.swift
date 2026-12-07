import Foundation

func mnevoStorageDirectory(environment: [String: String] = ProcessInfo.processInfo.environment,
                           support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) throws -> URL {
    if let custom = environment["MNEVO_DATA_DIR"] ?? environment["CLIPKEEP_DATA_DIR"] { return URL(fileURLWithPath: custom, isDirectory: true) }
    let destination = support.appendingPathComponent("Mnevo", isDirectory: true)
    let legacy = support.appendingPathComponent("Clipkeep", isDirectory: true)
    if !FileManager.default.fileExists(atPath: destination.path), FileManager.default.fileExists(atPath: legacy.path) {
        try FileManager.default.moveItem(at: legacy, to: destination)
    }
    return destination
}
