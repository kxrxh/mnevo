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
        for (number, build, expected) in [
            ("0.3.2", "5", false), ("0.3.3", "6", true), ("0.3.1", "4", false),
        ] {
            let bytes = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleShortVersionString": number, "CFBundleVersion": build],
                format: .xml, options: 0)
            try bytes.write(to: contents.appendingPathComponent("Info.plist"), options: .atomic)
            XCTAssertEqual(updater.installedUpdate() != nil, expected)
        }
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
