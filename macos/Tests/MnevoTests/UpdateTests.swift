import AppKit
import XCTest

@testable import Mnevo

final class UpdateTests: XCTestCase {
    func testVersionsUseNumericComponentsAndBuildNumbers() {
        XCTAssertLessThan(
            UpdateVersion(number: "0.3.9", build: 9),
            UpdateVersion(number: "0.3.10", build: 1))
        XCTAssertLessThan(
            UpdateVersion(number: "0.3.2", build: 4),
            UpdateVersion(number: "0.3.2", build: 5))
    }

    func testReleaseParsingOnlyAcceptsStableVersionTags() throws {
        let release = try MnevoRelease.decode(
            Data(#"{"tag_name":"v0.3.3","draft":false,"prerelease":false,"body":"Changes"}"#.utf8))
        XCTAssertEqual(release.version, "0.3.3")
        XCTAssertEqual(
            release.pageURL.absoluteString, "https://github.com/kxrxh/mnevo/releases/tag/v0.3.3")
        for json in [
            #"{"tag_name":"v0.3.3-rc1","draft":false,"prerelease":false}"#,
            #"{"tag_name":"v0.3.3","draft":true,"prerelease":false}"#,
            #"{"tag_name":"v0.3.3","draft":false,"prerelease":true}"#,
        ] {
            XCTAssertThrowsError(try MnevoRelease.decode(Data(json.utf8)))
        }
    }

    func testInstalledUpdateReadsReplacedBundleMetadata() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        let app = directory.appendingPathComponent("Mnevo.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let updater = AppUpdater(
            bundleURL: app, running: UpdateVersion(number: "0.3.2", build: 5))
        let executable = contents.appendingPathComponent("MacOS/Mnevo")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        func writePlist(_ number: String, _ build: String, identifier: String = "dev.kxrxh.mnevo")
            throws
        {
            let bytes = try PropertyListSerialization.data(
                fromPropertyList: [
                    "CFBundleIdentifier": identifier, "CFBundleExecutable": "Mnevo",
                    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": number,
                    "CFBundleVersion": build,
                ],
                format: .xml, options: 0)
            try bytes.write(to: contents.appendingPathComponent("Info.plist"), options: .atomic)
        }
        try writePlist("0.3.3", "6")
        XCTAssertNil(updater.installedUpdate())
        try FileManager.default.copyItem(atPath: "/bin/echo", toPath: executable.path)
        try writePlist("0.3.3", "6", identifier: "other.bundle")
        XCTAssertNil(updater.installedUpdate())
        for (number, build, expected) in [
            ("0.3.2", "5", false), ("0.3.3", "6", true), ("0.3.1", "4", false),
        ] {
            try writePlist(number, build)
            XCTAssertEqual(updater.installedUpdate() != nil, expected)
        }
    }

    func testHomebrewTimeoutStopsProcessAndAllowsRetry() throws {
        for capture in [false, true] {
            let slow = Process()
            slow.executableURL = URL(fileURLWithPath: "/bin/sleep")
            slow.arguments = ["30"]
            defer { if slow.isRunning { slow.terminate() } }
            XCTAssertThrowsError(try AppUpdater.run(slow, captureOutput: capture, timeout: 0.1)) {
                error in
                XCTAssertTrue(error.localizedDescription.contains("timed out"))
            }
            XCTAssertFalse(slow.isRunning)
        }
        let next = Process()
        next.executableURL = URL(fileURLWithPath: "/bin/echo")
        next.arguments = ["ok"]
        XCTAssertEqual(try AppUpdater.run(next, captureOutput: true, timeout: 3), Data("ok\n".utf8))
    }

    func testUpdaterDrainsOutputAcrossMultipleReadsBeforeReturning() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/echo")
        let output = String(repeating: "mnevo", count: 20_000) + " end"
        process.arguments = [output]
        XCTAssertEqual(
            try AppUpdater.run(process, captureOutput: true, timeout: 5), Data((output + "\n").utf8)
        )
    }

    func testHomebrewMetadataMustReferToTheRunningApplication() throws {
        let data = Data(
            #"{"casks":[{"version":"0.3.3","installed":"0.3.2","artifacts":[{"app":["Mnevo.app"],"target":"/Applications/Mnevo.app"}]}]}"#
                .utf8)
        XCTAssertEqual(
            try AppUpdater.homebrewVersion(
                data, bundleURL: URL(fileURLWithPath: "/Applications/Mnevo.app")),
            "0.3.3")
        XCTAssertNil(
            try AppUpdater.homebrewVersion(
                data, bundleURL: URL(fileURLWithPath: "/Volumes/Mnevo/Mnevo.app")))
    }

    func testRelaunchWaitsForPreviousProcessAndRejectsInvalidPID() throws {
        let missingApp = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).app")
        XCTAssertThrowsError(try launchUpdatedApp(missingApp, after: -1))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        let helper = try launchUpdatedApp(missingApp, after: process.processIdentifier)
        defer { if helper.isRunning { helper.terminate() } }
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertTrue(
            helper.isRunning, "The replacement must wait while the old process is running")
        process.terminate()
        process.waitUntilExit()
        helper.waitUntilExit()
        XCTAssertNotEqual(helper.terminationStatus, 0, "The missing test app must not launch")
    }
}
