import CryptoKit
import Foundation

extension AppUpdater {
    func install(
        _ release: MnevoRelease, completion: @escaping (Result<UpdateVersion, Error>) -> Void
    ) {
        Task.detached(priority: .utility) { [self] in
            let result: Result<UpdateVersion, Error>
            do {
                result = .success(try await downloadAndInstall(release))
            } catch {
                result = .failure(error)
            }
            await MainActor.run { completion(result) }
        }
    }

    private func downloadAndInstall(_ release: MnevoRelease) async throws -> UpdateVersion {
        guard release.version.compare(running.number, options: .numeric) == .orderedDescending
        else {
            throw MnevoError(message: "This release isn’t newer than the running app.")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let url = release.downloadURL
        let (checksum, response) = try await session.data(
            from: url.appendingPathExtension("sha256"))
        guard (response as? HTTPURLResponse)?.statusCode == 200, checksum.count <= 256 else {
            throw MnevoError(
                message: "Couldn’t download the checksum from GitHub. Try again later.")
        }
        let (image, download) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: image) }
        guard (download as? HTTPURLResponse)?.statusCode == 200 else {
            throw MnevoError(
                message: "Couldn’t download the installer from GitHub. Try again later.")
        }
        return try installImage(image, checksum: checksum, release: release)
    }

    func installImage(_ image: URL, checksum: Data, release: MnevoRelease) throws -> UpdateVersion {
        try release.verify(image, checksum: checksum)
        let files = FileManager.default
        let staging = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundleURL,
            create: true)
        defer { try? files.removeItem(at: staging) }
        let installer = staging.appendingPathComponent("Mnevo.dmg")
        try files.moveItem(at: image, to: installer)
        try verifyReleaseSignature(at: installer, identifier: "dev.kxrxh.mnevo.installer")
        let mount = staging.appendingPathComponent("volume", isDirectory: true)
        try files.createDirectory(at: mount, withIntermediateDirectories: false)
        let candidate = staging.appendingPathComponent("Mnevo.app", isDirectory: true)
        try Self.run(
            "/usr/bin/hdiutil",
            [
                "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path,
                installer.path,
            ])
        do {
            try files.copyItem(at: mount.appendingPathComponent("Mnevo.app"), to: candidate)
        } catch {
            try? Self.run("/usr/bin/hdiutil", ["detach", mount.path])
            throw error
        }
        try Self.run("/usr/bin/hdiutil", ["detach", mount.path])
        return try replaceApp(with: candidate, release: release)
    }

    func replaceApp(with candidate: URL, release: MnevoRelease) throws -> UpdateVersion {
        guard let version = Self.version(at: candidate), version.number == release.version,
            version > running
        else {
            throw MnevoError(message: "The downloaded app doesn’t match this release or this Mac.")
        }
        try verifyReleaseSignature(at: candidate, identifier: "dev.kxrxh.mnevo")
        if usesLocalSigning { try signLocalUpdate(at: candidate) }
        return try swapVerifiedApp(candidate, version: version)
    }

    func swapVerifiedApp(_ candidate: URL, version: UpdateVersion) throws -> UpdateVersion {
        guard Self.version(at: bundleURL) == running else {
            throw MnevoError(message: "The installed app changed. Check for updates again.")
        }
        // Both bundles are on the same volume. A failed swap leaves the original in place.
        guard renamex_np(candidate.path, bundleURL.path, UInt32(RENAME_SWAP)) == 0 else {
            throw MnevoError(
                message:
                    "Couldn’t replace Mnevo here. Open Release Notes to download the DMG and drag Mnevo into Applications."
            )
        }
        return version
    }

    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 60) throws
    {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + timeout) == .timedOut && process.isRunning {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut && process.isRunning {
                Darwin.kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 2)
            }
            throw MnevoError(
                message: "Installation timed out. Try again or download the DMG from Release Notes."
            )
        }
        guard process.terminationStatus == 0 else {
            throw MnevoError(
                message:
                    "Couldn’t open or verify the installer. Try again or download the DMG from Release Notes."
            )
        }
    }
}

extension MnevoRelease {
    func verify(_ file: URL, checksum: Data) throws {
        let mismatch = MnevoError(
            message: "The download doesn’t match the GitHub release. Try downloading it again.")
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            (1...128 * 1024 * 1024).contains(size)
        else { throw mismatch }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard checksum == Data("\(hash)  \(downloadURL.lastPathComponent)\n".utf8) else {
            throw mismatch
        }
    }
}
