import AppKit
import XCTest

@testable import Mnevo

final class UpdateTests: XCTestCase {
    func testPackagedUpdateInTemporaryInstallation() throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["MNEVO_TEST_DMG"] else {
            throw XCTSkip("Set MNEVO_TEST_DMG and MNEVO_TEST_PREVIOUS_APP for a packaged update.")
        }
        let source = URL(fileURLWithPath: try XCTUnwrap(env["MNEVO_TEST_PREVIOUS_APP"]))
        let image = URL(fileURLWithPath: path)
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let current = root.appendingPathComponent("Mnevo.app")
        try files.copyItem(at: source, to: current)
        let updater = AppUpdater(
            bundleURL: current, running: try XCTUnwrap(AppUpdater.version(at: current)))
        let release = MnevoRelease(
            version: try XCTUnwrap(
                image.lastPathComponent.components(separatedBy: "-").dropFirst().first))
        let copy = root.appendingPathComponent("download")
        try files.copyItem(at: image, to: copy)
        let checksum = try Data(contentsOf: image.appendingPathExtension("sha256"))
        let version = try updater.installImage(copy, checksum: checksum, release: release)
        XCTAssertEqual(version.number, release.version)
        XCTAssertEqual(updater.installedUpdate(), version)
        try AppUpdater.run("/usr/bin/codesign", ["--verify", "--strict", current.path])
        if !updater.usesLocalSigning {
            try updater.verifyReleaseSignature(at: current, identifier: "dev.kxrxh.mnevo")
        }
    }

    func testVersionsUseNumericComponentsAndBuildNumbers() {
        XCTAssertLessThan(
            UpdateVersion(number: "0.3.9", build: 9),
            UpdateVersion(number: "0.3.10", build: 1))
        XCTAssertLessThan(
            UpdateVersion(number: "0.3.2", build: 4),
            UpdateVersion(number: "0.3.2", build: 5))
    }

    func testReleaseRedirectSelectsTheTaggedGitHubInstaller() throws {
        let page = "https://github.com/kxrxh/mnevo/releases/tag/v0.3.6"
        let release = try MnevoRelease.decode(XCTUnwrap(URL(string: page)))
        XCTAssertEqual(release.version, "0.3.6")
        XCTAssertEqual(release.pageURL.absoluteString, page)
        XCTAssertEqual(
            release.downloadURL.absoluteString,
            "https://github.com/kxrxh/mnevo/releases/download/v0.3.6/Mnevo-0.3.6-arm64-local.dmg")
        for invalid in [
            page + "-rc1", page + "/extra", page + "?draft=true",
            page.replacingOccurrences(of: "kxrxh", with: "someone"),
            page.replacingOccurrences(of: "github.com", with: "example.com"),
            MnevoRelease.latestURL.absoluteString,
        ] {
            let url = try XCTUnwrap(URL(string: invalid))
            XCTAssertThrowsError(try MnevoRelease.decode(url))
        }
    }

    func testInstallerRequiresMatchingBytesAndReleaseFilename() throws {
        let image = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: image) }
        try Data("abc".utf8).write(to: image)
        let release = MnevoRelease(version: "0.3.6")
        let checksum = Data(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  Mnevo-0.3.6-arm64-local.dmg\n"
                .utf8)
        try release.verify(image, checksum: checksum)
        XCTAssertThrowsError(try MnevoRelease(version: "0.3.5").verify(image, checksum: checksum))
        try Data("abd".utf8).write(to: image)
        XCTAssertThrowsError(try release.verify(image, checksum: checksum))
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

    func testInstallerRejectsMismatchedOrChangedAppsAndSwapsOnce() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        func makeApp(_ name: String, _ version: String, localSigning: Bool = false) throws -> URL {
            let url = root.appendingPathComponent(name + ".app")
            let contents = url.appendingPathComponent("Contents")
            let bin = contents.appendingPathComponent("MacOS")
            try files.createDirectory(at: bin, withIntermediateDirectories: true)
            let resources = contents.appendingPathComponent("Resources")
            try files.createDirectory(at: resources, withIntermediateDirectories: true)
            try Data("fixture".utf8).write(to: resources.appendingPathComponent("MnevoRelease.cer"))
            try files.copyItem(
                at: URL(fileURLWithPath: "/bin/echo"),
                to: bin.appendingPathComponent("Mnevo"))
            let plist = try PropertyListSerialization.data(
                fromPropertyList: [
                    "CFBundleIdentifier": "dev.kxrxh.mnevo", "CFBundleExecutable": "Mnevo",
                    "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version,
                    "CFBundleVersion": "1", "MnevoLocalSigning": localSigning,
                ], format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))
            return url
        }
        let current = try makeApp("Original", "0.3.5")
        let candidate = try makeApp("New", "0.3.6")
        let running = UpdateVersion(number: "0.3.5", build: 1)
        let updater = AppUpdater(bundleURL: current, running: running)
        let release = MnevoRelease(version: "0.3.6")
        XCTAssertThrowsError(try updater.replaceApp(with: candidate, release: release))
        XCTAssertEqual(AppUpdater.version(at: current), running)
        try AppUpdater.run("/usr/bin/codesign", ["--force", "--sign", "-", candidate.path])
        XCTAssertThrowsError(
            try updater.replaceApp(with: candidate, release: MnevoRelease(version: "0.3.7")))
        let stale = AppUpdater(
            bundleURL: current, running: UpdateVersion(number: "0.3.4", build: 1))
        let version = try XCTUnwrap(AppUpdater.version(at: candidate))
        XCTAssertThrowsError(try stale.swapVerifiedApp(candidate, version: version))
        XCTAssertEqual(AppUpdater.version(at: current), running)
        let local = try makeApp("Local", "0.3.5", localSigning: true)
        let localUpdater = AppUpdater(bundleURL: local, running: running)
        XCTAssertThrowsError(try localUpdater.replaceApp(with: candidate, release: release)) {
            XCTAssertTrue($0.localizedDescription.contains("release signature"))
        }
        XCTAssertEqual(AppUpdater.version(at: local), running)
        XCTAssertThrowsError(try updater.replaceApp(with: candidate, release: release))
        XCTAssertEqual(AppUpdater.version(at: current), running)
        let installed = try updater.swapVerifiedApp(candidate, version: version)
        XCTAssertEqual(installed.number, release.version)
        XCTAssertEqual(updater.installedUpdate(), installed)
        XCTAssertEqual(AppUpdater.version(at: candidate), running)
    }

    func testInstallerTimeoutAllowsRetry() throws {
        XCTAssertThrowsError(try AppUpdater.run("/bin/sleep", ["30"], timeout: 0.1)) { error in
            XCTAssertTrue(error.localizedDescription.contains("timed out"))
        }
        try AppUpdater.run("/usr/bin/true", [])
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
