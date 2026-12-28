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
    static let latestURL = URL(string: "https://github.com/kxrxh/mnevo/releases/latest")!
    let version: String

    var downloadURL: URL {
        URL(
            string:
                "https://github.com/kxrxh/mnevo/releases/download/v\(version)/Mnevo-\(version)-arm64-local.dmg"
        )!
    }

    var pageURL: URL {
        URL(string: "https://github.com/kxrxh/mnevo/releases/tag/v\(version)")!
    }

    // GitHub redirects /latest to the stable release without using the REST API quota.
    static func decode(_ url: URL) throws -> MnevoRelease {
        let version = String(url.lastPathComponent.dropFirst())
        let release = MnevoRelease(version: version)
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+\z"#, options: .regularExpression) != nil,
            url.absoluteString == release.pageURL.absoluteString
        else {
            throw MnevoError(message: "Couldn’t read the latest Mnevo release. Try again later.")
        }
        return release
    }
}

final class AppUpdater {
    let bundleURL: URL
    let running: UpdateVersion
    let usesLocalSigning: Bool

    init(bundleURL: URL, running: UpdateVersion) {
        self.bundleURL = bundleURL
        self.running = running
        usesLocalSigning =
            Bundle(url: bundleURL)?.object(forInfoDictionaryKey: "MnevoLocalSigning")
            as? Bool == true
    }

    func installedUpdate() -> UpdateVersion? {
        guard let version = Self.version(at: bundleURL), version > running else { return nil }
        return version
    }

    static func version(at bundleURL: URL) -> UpdateVersion? {
        guard bundleURL.pathExtension == "app",
            let data = try? Data(
                contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist")),
            let fields = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
            fields["CFBundleIdentifier"] as? String == "dev.kxrxh.mnevo",
            fields["CFBundleExecutable"] as? String == "Mnevo",
            fields["CFBundlePackageType"] as? String == "APPL",
            let number = fields["CFBundleShortVersionString"] as? String,
            number.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
            let build = Int(fields["CFBundleVersion"] as? String ?? ""), build > 0
        else { return nil }
        let version = UpdateVersion(number: number, build: build)
        let executable = bundleURL.appendingPathComponent("Contents/MacOS/Mnevo")
        #if arch(arm64)
            let architecture = NSBundleExecutableArchitectureARM64
        #else
            let architecture = NSBundleExecutableArchitectureX86_64
        #endif
        guard FileManager.default.isExecutableFile(atPath: executable.path),
            (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
            let architectures = CFBundleCopyExecutableArchitecturesForURL(executable as CFURL)
                as? [NSNumber],
            architectures.contains(NSNumber(value: architecture))
        else { return nil }
        return version
    }

    @discardableResult
    func check(_ completion: @escaping (Result<MnevoRelease, Error>) -> Void)
        -> URLSessionDataTask
    {
        var request = URLRequest(url: MnevoRelease.latestURL, timeoutInterval: 20)
        request.httpMethod = "HEAD"
        request.setValue("Mnevo/\(running.number)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = URLSession.shared.dataTask(with: request) { _, response, error in
            let result = Result<MnevoRelease, Error> {
                if let error { throw error }
                guard (response as? HTTPURLResponse)?.statusCode == 200, let url = response?.url
                else {
                    throw MnevoError(message: "Couldn’t check for updates. Try again later.")
                }
                return try MnevoRelease.decode(url)
            }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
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
                try self.restartApp()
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
