import AppKit

struct UpdateVersion: Comparable {
    let number: String
    let build: Int

    static var current: UpdateVersion {
        UpdateVersion(
            number: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String
                ?? "Development",
            build: Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
                ?? 0)
    }

    static func < (lhs: UpdateVersion, rhs: UpdateVersion) -> Bool {
        let order = lhs.number.compare(rhs.number, options: .numeric)
        return order == .orderedAscending || (order == .orderedSame && lhs.build < rhs.build)
    }
}

struct MnevoRelease {
    let version: String

    var pageURL: URL {
        URL(string: "https://github.com/kxrxh/mnevo/releases/tag/v\(version)")!
    }

    static func decode(_ data: Data) throws -> MnevoRelease {
        struct Response: Decodable {
            let tagName: String
            let draft: Bool
            let prerelease: Bool
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(Response.self, from: data)
        guard !response.draft, !response.prerelease,
            response.tagName.range(of: "^v[0-9]+\\.[0-9]+\\.[0-9]+$", options: .regularExpression)
                != nil
        else {
            throw MnevoError(message: "Couldn’t read the latest Mnevo release. Try again later.")
        }
        return MnevoRelease(version: String(response.tagName.dropFirst()))
    }
}

final class AppUpdater {
    let bundleURL: URL
    let running: UpdateVersion
    private let queue = DispatchQueue(label: "dev.kxrxh.mnevo.updates", qos: .utility)

    init(bundleURL: URL, running: UpdateVersion) {
        self.bundleURL = bundleURL
        self.running = running
    }

    func installedUpdate() -> UpdateVersion? {
        guard bundleURL.pathExtension == "app",
            let data = try? Data(
                contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist")),
            let fields = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
            let number = fields["CFBundleShortVersionString"] as? String
        else { return nil }
        let version = UpdateVersion(
            number: number, build: Int(fields["CFBundleVersion"] as? String ?? "") ?? 0)
        return version > running ? version : nil
    }

    @discardableResult
    func check(_ completion: @escaping (Result<(MnevoRelease, Bool), Error>) -> Void)
        -> URLSessionDataTask
    {
        let url = URL(string: "https://api.github.com/repos/kxrxh/mnevo/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Mnevo/\(running.number)", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: request) { [self] data, response, error in
            queue.async { [self] in
                let result = Result<(MnevoRelease, Bool), Error> {
                    if let error { throw error }
                    guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                        data.count <= 1024 * 1024
                    else {
                        throw MnevoError(message: "Couldn’t check for updates. Try again later.")
                    }
                    let release = try MnevoRelease.decode(data)
                    let newer =
                        release.version.compare(running.number, options: .numeric)
                        == .orderedDescending
                    let managed = newer && (try? brewVersion()) != nil
                    return (release, managed)
                }
                DispatchQueue.main.async { completion(result) }
            }
        }
        task.resume()
        return task
    }

    func install(
        _ release: MnevoRelease, completion: @escaping (Result<UpdateVersion, Error>) -> Void
    ) {
        queue.async { [self] in
            let result = Result<UpdateVersion, Error> {
                _ = try runBrew(["update"])
                guard let version = try brewVersion() else {
                    throw MnevoError(
                        message:
                            "This copy of Mnevo isn’t managed by Homebrew. Download the update instead."
                    )
                }
                guard version.compare(release.version, options: .numeric) != .orderedAscending
                else {
                    throw MnevoError(
                        message:
                            "This release is still reaching Homebrew. Try again in a few minutes.")
                }
                _ = try runBrew([
                    "upgrade", "--cask", "--require-sha", "--no-quit", "--no-ask",
                    "kxrxh/tap/mnevo",
                ])
                guard let installed = installedUpdate() else {
                    throw MnevoError(
                        message: "Mnevo hasn’t changed on disk yet. Try checking for updates again."
                    )
                }
                return installed
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func homebrewVersion(_ data: Data, bundleURL: URL) throws -> String? {
        struct Info: Decodable {
            struct Cask: Decodable {
                struct Artifact: Decodable { let target: String? }
                let version: String
                let installed: String?
                let artifacts: [Artifact]
            }
            let casks: [Cask]
        }
        let info = try JSONDecoder().decode(Info.self, from: data)
        return info.casks.first { cask in
            cask.installed != nil
                && cask.artifacts.contains { artifact in
                    artifact.target.map {
                        URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath()
                            == bundleURL.standardizedFileURL.resolvingSymlinksInPath()
                    } ?? false
                }
        }?.version
    }

    private func brewVersion() throws -> String? {
        try Self.homebrewVersion(
            runBrew(["info", "--json=v2", "--cask", "kxrxh/tap/mnevo"], captureOutput: true),
            bundleURL: bundleURL)
    }

    private func runBrew(_ arguments: [String], captureOutput: Bool = false) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] =
            "/opt/homebrew/bin:/opt/homebrew/sbin:"
            + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        for key in [
            "HOMEBREW_NO_AUTO_UPDATE", "HOMEBREW_NO_INSTALL_CLEANUP",
            "HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK", "HOMEBREW_NO_ANALYTICS",
        ] { environment[key] = "1" }
        process.environment = environment
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = captureOutput ? pipe : FileHandle.nullDevice
        try process.run()
        var data = Data()
        if captureOutput {
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 8192), !chunk.isEmpty {
                data.append(chunk)
                if data.count > 256 * 1024 { data.removeFirst(data.count - 256 * 1024) }
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let command =
                arguments.first == "update" ? "brew update" : "brew upgrade --cask kxrxh/tap/mnevo"
            throw MnevoError(
                message:
                    "Homebrew couldn’t finish the update. Run \(command) in Terminal for details, then try again."
            )
        }
        return data
    }
}

extension AppDelegate {
    @objc func checkForUpdates(_ sender: Any?) {
        guard !preview, !focusModalWindow() else { return }
        closePreview()
        panel?.orderOut(nil)
        if updateWindow == nil {
            let updater = AppUpdater(bundleURL: Bundle.main.bundleURL, running: runningVersion)
            updateWindow = UpdateWindowController(updater: updater) { [weak self] in
                guard let self else { return }
                guard updater.installedUpdate() != nil else {
                    throw MnevoError(
                        message:
                            "The installed app changed. Check for updates again before restarting.")
                }
                _ = try launchUpdatedApp(
                    updater.bundleURL, after: ProcessInfo.processInfo.processIdentifier)
                NSApplication.shared.terminate(self)
            }
            updateWindow?.onClose = { [weak self] in self?.updateWindow = nil }
        }
        updateWindow?.window?.appearance = settings.nsAppearance
        NSApplication.shared.activate(ignoringOtherApps: true)
        updateWindow?.showWindow(nil)
        updateWindow?.window?.makeKeyAndOrderFront(nil)
        updateWindow?.check()
    }
}
