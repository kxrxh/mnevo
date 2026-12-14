import AppKit
import XCTest

@testable import Mnevo

final class StorageTests: AppKitTestCase {
    func testHourlyCleanupRunsWithoutACopyAndStopsWhenDisabled() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let app = AppDelegate(clipboard: .withUniqueName())
        defer { app.clipboard.releaseGlobally() }
        app.storage = try Storage(path: path.path)
        try app.storage.save(
            ClipboardCapture(
                title: "Example", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text", data: Data("test".utf8))
                ]))
        let limits = HistoryLimits(items: 10, megabytes: 1, days: 7)
        app.configureHistoryLimits(limits)
        XCTAssertEqual(app.storageQueue.sync { app.storage.historyLimits }, limits)
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        command.arguments = [path.path, "UPDATE clips SET captured_at = 1"]
        try command.run()
        command.waitUntilExit()
        XCTAssertEqual(command.terminationStatus, 0)
        let timer = try XCTUnwrap(app.expiryTimer)
        app.recording = false
        timer.fire()
        try app.storageQueue.sync {
            XCTAssertEqual(try app.storage.usage().count, 0)
            XCTAssertEqual(app.storage.historyLimits, limits)
        }
        app.configureHistoryLimits(HistoryLimits())
        app.storageQueue.sync {}
        XCTAssertFalse(timer.isValid)
        XCTAssertNil(app.expiryTimer)
    }

    func testSizeLimitOnCaptureAndUnpin() throws {
        let storage = try Storage(path: ":memory:")
        func save(_ byte: UInt8, _ size: Int) throws {
            try storage.save(
                ClipboardCapture(
                    title: String(byte), kind: "Image",
                    formats: [
                        ClipboardFormat(
                            item: 0, kind: "public.png", data: Data(repeating: byte, count: size))
                    ]))
        }
        try save(1, 600_000)
        try save(2, 500_000)
        let policy = HistoryLimits(megabytes: 1)
        XCTAssertEqual(try storage.removalsForLimits(policy), 1)
        XCTAssertEqual(try storage.setHistoryLimits(policy), 1)
        let id = try XCTUnwrap(storage.page(query: "").entries.first?.id)
        try storage.setPinned(id, pinned: true)
        try save(3, 700_000)
        XCTAssertThrowsError(try save(4, 1_000_001))
        XCTAssertEqual(try storage.usage().unpinnedBytes, 700_000)
        try storage.setPinned(id, pinned: false)
        XCTAssertEqual(try storage.page(query: "").entries.map(\.title), ["3"])
        try save(5, 400_000)
        XCTAssertEqual(try storage.page(query: "").entries.map(\.title), ["5"])
    }

    func testRetentionFailureRollsBackCaptureAndAllowsRetry() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "mnevo-retention-failure-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("history.sqlite").path
        let storage = try Storage(path: path)
        func clip(_ text: String) -> ClipboardCapture {
            ClipboardCapture(
                title: text, kind: "Text",
                formats: [
                    ClipboardFormat(item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))
                ])
        }
        func sql(_ statement: String) throws {
            let command = Process()
            command.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            command.arguments = [path, statement]
            try command.run()
            command.waitUntilExit()
            try require(command.terminationStatus == 0, "Could not configure the retention fixture")
        }

        try storage.save(clip("pinned bytes"))
        let pinned = try XCTUnwrap(storage.page(query: "").entries.first)
        try storage.rename(pinned.id, name: "Saved snippet")
        try storage.save(clip("previous"))
        try storage.setHistoryLimits(HistoryLimits(items: 1))
        let before = try storage.page(query: "").entries
        try sql(
            """
            CREATE TRIGGER fail_retention BEFORE DELETE ON clips WHEN OLD.pinned = 0 BEGIN
                SELECT RAISE(FAIL, 'retention fixture failure');
            END;
            """
        )

        XCTAssertThrowsError(try storage.save(clip("next")))
        let failed = try storage.page(query: "").entries
        try require(
            failed.map(\.id) == before.map(\.id),
            "A failed retention cleanup must roll back the new capture")
        try require(failed.first?.customTitle == "Saved snippet" && failed.first?.pinned == true)
        let keptFormats = try storage.load(pinned.id)
        try require(keptFormats.first?.data == Data("pinned bytes".utf8))

        try sql("DROP TRIGGER fail_retention")
        try storage.save(clip("next"))
        let retried = try storage.page(query: "").entries
        try require(retried.map(\.title) == ["Saved snippet", "next"])
        let previous = try storage.page(query: "previous")
        try require(previous.entries.isEmpty)

        try storage.setHistoryLimits(HistoryLimits(items: 0))
        try storage.save(clip("another"))
        try sql(
            "CREATE TRIGGER startup_fail BEFORE DELETE ON clips BEGIN SELECT RAISE(FAIL,'startup'); END;"
        )
        XCTAssertThrowsError(try storage.setHistoryLimits(HistoryLimits(items: 1)))
        XCTAssertEqual(
            storage.historyLimits.items, 0, "A rejected settings change must not take effect")
        let app = AppDelegate()
        app.storage = storage
        app.configureHistoryLimits(HistoryLimits(items: 1))
        try require(pump(until: { app.retentionIssue != nil }, timeout: 2))
        XCTAssertEqual(app.storageQueue.sync { storage.historyLimits.items }, 1)
        try sql("DROP TRIGGER startup_fail")
        try app.storageQueue.sync {
            try storage.save(clip("after restart"))
            XCTAssertEqual(
                try storage.page(query: "").entries.map(\.title),
                ["Saved snippet", "after restart"])
            try storage.setPinned(pinned.id, pinned: false)
            XCTAssertEqual(try storage.page(query: "").entries.map(\.title), ["after restart"])
        }
    }

    func testFormatsAndPreviewSurviveReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "clipkeep-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("history.sqlite").path
        let bytes = Data("{\\rtf1\\b Exact formatting}".utf8)
        var savedID: Int64 = 0
        do {
            let storage = try Storage(path: path)
            var fixture = ClipboardCapture(
                title: "Saved", kind: "Rich text",
                formats: [ClipboardFormat(item: 0, kind: "public.rtf", data: bytes)])
            fixture.preview = Data("Readable preview".utf8)
            try storage.save(fixture)
            let entries = try storage.json("list", as: [HistoryEntry].self)
            try require(entries.count == 1)
            savedID = entries[0].id
        }
        let reopened = try Storage(path: path)
        let restored = try reopened.load(savedID)
        try require(
            restored.count == 1 && restored[0].data == bytes && restored[0].kind == "public.rtf")
        let previewBytes = try reopened.data(savedID, item: 0, kind: "local.clipkeep.preview")
        try require(previewBytes == Data("Readable preview".utf8))
    }

    func testRetentionAndCompactionPreserveHistory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "mnevo-retention-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("history.sqlite").path
        let storage = try Storage(path: path)
        func save(_ text: String) throws {
            var capture = ClipboardCapture(
                title: text, kind: "Text",
                formats: [
                    ClipboardFormat(item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))
                ])
            capture.preview = Data(text.utf8)
            try storage.save(capture)
        }
        try save("oldest entry")
        try save("middle entry")
        try save("newest entry")
        guard try storage.removalsForLimits(HistoryLimits(items: 2)) == 1 else {
            throw MnevoError(message: "Storage limit plan did not identify the oldest excess entry")
        }
        guard try storage.setHistoryLimits(HistoryLimits(items: 2)) == 1 else {
            throw MnevoError(message: "Applying a storage limit did not remove excess history")
        }
        guard try storage.json("list", query: "oldest", as: [HistoryEntry].self).isEmpty else {
            throw MnevoError(message: "Pruned entries remained searchable")
        }
        try save("later entry")
        let limited = try storage.json("list", as: [HistoryEntry].self)
        guard limited.map(\.title) == ["later entry", "newest entry"] else {
            throw MnevoError(message: "New captures did not enforce the saved limit")
        }
        let otherConnection = try Storage(path: path)
        try otherConnection.save(
            ClipboardCapture(
                title: "external entry", kind: "Text",
                formats: [
                    ClipboardFormat(
                        item: 0, kind: "public.utf8-plain-text", data: Data("external entry".utf8))
                ]))
        guard try storage.removalsForLimits(HistoryLimits(items: 2)) == 1,
            try storage.setHistoryLimits(HistoryLimits(items: 2)) == 1
        else {
            throw MnevoError(message: "Reapplying the same limit did not enforce its deletion plan")
        }
        try storage.setHistoryLimits(HistoryLimits(items: 0))
        try save("unlimited entry")
        let usage = try storage.usage()
        guard usage.count == 3 && usage.diskBytes > 0 && usage.rawBytes >= usage.storedBytes else {
            throw MnevoError(
                message: "Storage usage did not include current history and disk files")
        }
        try storage.compact()
        let reopened = try Storage(path: path)
        let entries = try reopened.json("list", as: [HistoryEntry].self)
        guard entries.count == 3, let newest = entries.first,
            try reopened.load(newest.id).first?.data == Data("unlimited entry".utf8)
        else {
            throw MnevoError(message: "Compaction did not preserve clipboard payloads")
        }
    }

    func testAsyncPolicyPreservesNewerSettings() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        controller.setupWindow()
        defer {
            controller.settingsWindow?.close()
            controller.panel.close()
        }
        controller.storageInfo(nil)
        guard controller.settingsWindow?.isStorageTabSelected == true else {
            throw MnevoError(message: "Storage Info did not open the Storage tab")
        }
        controller.applyHistoryLimits(HistoryLimits(items: 2))
        var appearance = controller.settings
        appearance.fontSize = 17
        _ = controller.applySettings(appearance)
        func waitForStorage() -> Bool {
            let deadline = Date().addingTimeInterval(1)
            while controller.storageOperationPending && Date() < deadline {
                _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            return !controller.storageOperationPending
        }
        guard waitForStorage(), controller.settings.historyLimits.items == 2,
            controller.settings.fontSize == 17
        else {
            throw MnevoError(
                message: "Async storage policy did not save or overwrote newer appearance settings")
        }
        try controller.storageQueue.sync {
            for index in 0..<3 {
                let text = "Storage controller entry \(index)"
                try controller.storage.save(
                    ClipboardCapture(
                        title: text, kind: "Text",
                        formats: [
                            ClipboardFormat(
                                item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))
                        ]))
            }
            guard try controller.storage.usage().count == 2 else {
                throw MnevoError(message: "Controller policy was not enforced by capture storage")
            }
        }
        controller.compactStorage()
        guard waitForStorage() else {
            throw MnevoError(message: "Async compaction did not complete")
        }
        var unlimited = controller.settings
        unlimited.historyLimits.items = 0
        _ = controller.applySettings(unlimited)
        guard controller.storageQueue.sync(execute: { controller.storage.historyLimits.items }) == 0
        else {
            throw MnevoError(
                message: "Resetting retention to Unlimited did not update the storage queue")
        }
    }
}
