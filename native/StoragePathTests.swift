import Foundation

func runStoragePathTests() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mnevo-path-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let legacy = root.appendingPathComponent("Clipkeep")
    try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
    try Data("saved history".utf8).write(to: legacy.appendingPathComponent("history.sqlite"))
    let preview = try mnevoStoragePath(preview: true, environment: [:], support: root)
    precondition(preview == ":memory:")
    precondition(FileManager.default.fileExists(atPath: legacy.path), "Preview must not migrate normal history")
    precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Mnevo").path))
    let previewOverride = try mnevoStoragePath(preview: true, environment: ["MNEVO_DATA_DIR": root.appendingPathComponent("qa").path], support: root)
    precondition(previewOverride == root.appendingPathComponent("qa/history.sqlite").path)
    let moved = try mnevoStorageDirectory(environment: [:], support: root)
    guard FileManager.default.fileExists(atPath: moved.appendingPathComponent("history.sqlite").path) else { throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Existing Clipkeep history was not migrated"]) }
    let stored = try Data(contentsOf: moved.appendingPathComponent("history.sqlite"))
    precondition(stored == Data("saved history".utf8))
    try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
    try Data("older history".utf8).write(to: legacy.appendingPathComponent("history.sqlite"))
    _ = try mnevoStorageDirectory(environment: [:], support: root)
    let preserved = try Data(contentsOf: moved.appendingPathComponent("history.sqlite"))
    precondition(preserved == Data("saved history".utf8))
    let override = try mnevoStorageDirectory(environment: ["MNEVO_DATA_DIR": root.appendingPathComponent("demo").path], support: root)
    precondition(override.lastPathComponent == "demo")
    precondition(FileManager.default.fileExists(atPath: legacy.path))
    print("PASS: preview defaults stay in memory; normal history migration and explicit overrides preserve data")
}
