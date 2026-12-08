import Foundation

func mnevoStoragePath(
    preview: Bool, environment: [String: String] = ProcessInfo.processInfo.environment,
    support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
        0]
) throws -> String {
    if preview && environment["MNEVO_DATA_DIR"] == nil && environment["CLIPKEEP_DATA_DIR"] == nil {
        return ":memory:"
    }
    return try mnevoStorageDirectory(environment: environment, support: support)
        .appendingPathComponent("history.sqlite").path
}

func mnevoStorageDirectory(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
        0]
) throws -> URL {
    if let custom = environment["MNEVO_DATA_DIR"] ?? environment["CLIPKEEP_DATA_DIR"] {
        return URL(fileURLWithPath: custom, isDirectory: true)
    }
    let destination = support.appendingPathComponent("Mnevo", isDirectory: true)
    let legacy = support.appendingPathComponent("Clipkeep", isDirectory: true)
    if !FileManager.default.fileExists(atPath: destination.path),
        FileManager.default.fileExists(atPath: legacy.path)
    {
        try FileManager.default.moveItem(at: legacy, to: destination)
    }
    return destination
}
