import AppKit

final class UpdateWindowController: NSWindowController, NSWindowDelegate {
    enum State {
        case checking, current, installing, restarting
        case available(MnevoRelease, homebrew: Bool)
        case ready(UpdateVersion)
        case failed(String)
    }

    let heading = NSTextField(wrappingLabelWithString: "")
    let message = NSTextField(wrappingLabelWithString: "")
    let primaryButton = NSButton()
    private let versionLabel = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private let later = NSButton()
    private let updater: AppUpdater
    private let restart: () throws -> Void
    private var request: URLSessionDataTask?
    private var generation = 0
    private var release: MnevoRelease?
    private var state: State = .checking
    var onClose: (() -> Void)?

    private var busy: Bool {
        switch state {
        case .checking, .installing, .restarting: return true
        default: return false
        }
    }

    init(updater: AppUpdater, restart: @escaping () throws -> Void) {
        self.updater = updater
        self.restart = restart
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 260),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Mnevo Updates"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        // Avoid IconServices: resolving the application icon can block the main thread.
        let iconURL = updater.bundleURL.appendingPathComponent("Contents/Resources/Mnevo.icns")
        let icon = NSImageView(
            image: NSImage(contentsOf: iconURL)
                ?? NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Mnevo")
                ?? NSImage())
        icon.imageScaling = .scaleProportionallyDown
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        heading.maximumNumberOfLines = 2
        versionLabel.font = .systemFont(ofSize: 12)
        versionLabel.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 13)
        message.maximumNumberOfLines = 4
        message.isSelectable = true

        let notes = NSButton(
            title: "Release Notes", target: self, action: #selector(openReleaseNotes))
        notes.isBordered = false
        notes.contentTintColor = .controlAccentColor
        later.title = "Close"
        later.target = self
        later.action = #selector(closeWindow)
        later.bezelStyle = .rounded
        later.keyEquivalent = "\u{1b}"
        primaryButton.target = self
        primaryButton.action = #selector(performAction)
        primaryButton.bezelStyle = .rounded
        primaryButton.keyEquivalent = "\r"
        primaryButton.setContentHuggingPriority(.required, for: .horizontal)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false

        let footer = NSStackView(views: [notes, NSView(), progress, later, primaryButton])
        footer.alignment = .centerY
        footer.spacing = 8
        let content = window.contentView!
        for view in [icon, heading, versionLabel, message, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            icon.widthAnchor.constraint(equalToConstant: 48),
            icon.heightAnchor.constraint(equalToConstant: 48),
            heading.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            heading.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            heading.topAnchor.constraint(equalTo: icon.topAnchor),
            versionLabel.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            versionLabel.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            versionLabel.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 6),
            message.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            message.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            message.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 16),
            message.bottomAnchor.constraint(lessThanOrEqualTo: footer.topAnchor, constant: -20),
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            footer.heightAnchor.constraint(equalToConstant: 32),
            progress.widthAnchor.constraint(equalToConstant: 16),
            progress.heightAnchor.constraint(equalToConstant: 16),
        ])
        render(.checking)
        window.center()
    }

    required init?(coder: NSCoder) { nil }
    deinit { request?.cancel() }

    func check() {
        if case .installing = state { return }
        if case .restarting = state { return }
        request?.cancel()
        generation += 1
        let requestGeneration = generation
        if let installed = updater.installedUpdate() {
            render(.ready(installed))
            return
        }
        render(.checking)
        request = updater.check { [weak self] result in
            guard let self, generation == requestGeneration else { return }
            request = nil
            if let installed = updater.installedUpdate() {
                render(.ready(installed))
                return
            }
            switch result {
            case .success(let (latest, managed)):
                release = latest
                render(
                    latest.version.compare(updater.running.number, options: .numeric)
                        == .orderedDescending
                        ? .available(latest, homebrew: managed) : .current)
            case .failure(let error): render(.failed(error.localizedDescription))
            }
        }
    }

    func render(_ state: State) {
        self.state = state
        versionLabel.stringValue = "Running Mnevo \(updater.running.number)"
        later.title = "Close"
        switch state {
        case .checking:
            heading.stringValue = "Checking for updates…"
            message.stringValue = "Looking for the latest Mnevo release."
            primaryButton.title = "Checking…"
        case .current:
            heading.stringValue = "Mnevo is up to date"
            message.stringValue = "You’re running the latest version."
            primaryButton.title = "Check Again"
        case .available(let latest, let homebrew):
            release = latest
            heading.stringValue = "Mnevo \(latest.version) is available"
            message.stringValue =
                homebrew
                ? "Download and install the update, then restart when you’re ready."
                : "Download the update and replace Mnevo in Applications. Return here to restart."
            primaryButton.title = homebrew ? "Update Mnevo" : "Download Update"
            later.title = "Not Now"
        case .installing:
            heading.stringValue = "Installing Mnevo…"
            message.stringValue =
                "Your clipboard history will be kept. You can restart when installation finishes."
            primaryButton.title = "Installing…"
        case .ready(let installed):
            heading.stringValue = "Ready to restart"
            message.stringValue =
                "Mnevo \(installed.number) is installed. Restart to start using it."
            primaryButton.title = "Restart Mnevo"
            later.title = "Later"
        case .restarting:
            heading.stringValue = "Restarting Mnevo…"
            message.stringValue = "Opening the updated app."
            primaryButton.title = "Restarting…"
        case .failed(let detail):
            heading.stringValue = "Mnevo couldn’t update"
            message.stringValue = detail
            primaryButton.title = "Try Again"
        }
        primaryButton.isEnabled = !busy
        if busy { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
    }

    @objc private func performAction() {
        switch state {
        case .current, .failed: check()
        case .available(let latest, let homebrew):
            guard homebrew else {
                NSWorkspace.shared.open(
                    URL(
                        string:
                            "https://github.com/kxrxh/mnevo/releases/download/v\(latest.version)/Mnevo-\(latest.version)-arm64-local.dmg"
                    )!)
                return
            }
            render(.installing)
            updater.install(latest) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let installed): render(.ready(installed))
                case .failure(let error): render(.failed(error.localizedDescription))
                }
                if window?.isVisible != true { onClose?() }
            }
        case .ready:
            render(.restarting)
            do { try restart() } catch { render(.failed(error.localizedDescription)) }
        default: break
        }
    }

    @objc private func openReleaseNotes() {
        NSWorkspace.shared.open(
            release?.pageURL ?? URL(string: "https://github.com/kxrxh/mnevo/releases/latest")!)
    }

    @objc private func closeWindow() { close() }

    func windowDidBecomeKey(_ notification: Notification) {
        if !busy, let installed = updater.installedUpdate() { render(.ready(installed)) }
    }

    func windowWillClose(_ notification: Notification) {
        // Keep one installer alive if its window is hidden, so reopening cannot start a second one.
        if case .installing = state { return }
        request?.cancel()
        onClose?()
    }
}
