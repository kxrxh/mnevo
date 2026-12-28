import AppKit

private final class GuideWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

final class HelpWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    // MARK: - Guide content

    init(settings: AppSettings, recording: Bool = true) {
        let window = GuideWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 540),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Quick Guide"
        window.isReleasedWhenClosed = false
        window.appearance = settings.nsAppearance
        super.init(window: window)
        window.delegate = self

        let previewDetail: String
        if settings.hoverPreview {
            previewDetail =
                "Hold the pointer over an item for \(String(format: "%.1f", settings.hoverDelay)) s."
        } else {
            previewDetail = "Enable hover previews in Settings → General."
        }
        let header = guideStack(
            [
                guideLabel("Using Mnevo", size: 20, weight: .semibold),
                guideLabel("Your clipboard history stays on this Mac.", size: 12, secondary: true),
            ], spacing: 6)
        let openKeys =
            settings.openShortcut?.displayName
            ?? (settings.showMenuBarIcon ? "Menu-bar icon" : "Finder")
        let openDetail =
            settings.openShortcut == nil && !settings.showMenuBarIcon
            ? "Reopen Mnevo from Finder to enable a shortcut in Settings."
            : "Type to search. Press ↑ or ↓ to browse results."
        let steps = guideStack(
            [
                guideStep(
                    "clipboard", "Copy as usual",
                    recording
                        ? "Text, images and file references are saved automatically."
                        : "Recording is paused. Use More → Resume Recording.", "⌘C"),
                guideStep("magnifyingglass", "Open and find", openDetail, openKeys),
                guideStep(
                    "arrow.turn.down.left",
                    settings.pasteOnSelect ? "Paste a saved item" : "Copy a saved item",
                    settings.pasteOnSelect
                        ? "Paste into the previous app with Accessibility access."
                        : "Use ⌘V to paste or turn on automatic paste in Settings → General.",
                    "Return · ⌘1–9"),
                guideStep(
                    "eye", "Preview an item", previewDetail,
                    settings.hoverPreview ? "Hover" : "Off"),
                guideStep(
                    "gearshape", "Change settings", "Shortcuts, appearance, startup and storage.",
                    "⌘,"),
            ], spacing: 16)
        let settingsButton = NSButton(
            title: "Open Settings", target: self, action: #selector(openSettings))
        settingsButton.bezelStyle = .rounded
        settingsButton.identifier = NSUserInterfaceItemIdentifier("guideOpenSettings")
        settingsButton.setContentHuggingPriority(.required, for: .horizontal)
        let footer = NSStackView(views: [
            guideLabel("File references point to the original files.", size: 12, secondary: true),
            settingsButton,
        ])
        footer.distribution = .fill
        footer.spacing = 16
        let content = guideStack([header, steps, footer], spacing: 22)
        content.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(
                equalTo: window.contentView!.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(
                equalTo: window.contentView!.trailingAnchor, constant: -24),
            content.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 24),
            content.bottomAnchor.constraint(
                lessThanOrEqualTo: window.contentView!.bottomAnchor, constant: -24),
        ])
        window.center()
    }

    // MARK: - Window actions

    required init?(coder: NSCoder) { nil }

    @objc private func openSettings() { onOpenSettings?() }

    func windowWillClose(_ notification: Notification) { onClose?() }
}

// MARK: - Guide view builders

private func guideLabel(
    _ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
    secondary: Bool = false
) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: size, weight: weight)
    field.textColor = secondary ? .secondaryLabelColor : .labelColor
    return field
}

private func guideStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    for view in views {
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    return stack
}

private func guideStep(_ symbol: String, _ title: String, _ detail: String, _ keys: String)
    -> NSView
{
    let icon = NSImageView(
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
    )
    icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular)
    icon.contentTintColor = .secondaryLabelColor
    icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
    let text = guideStack(
        [guideLabel(title, weight: .semibold), guideLabel(detail, size: 12, secondary: true)],
        spacing: 4)
    text.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let shortcut = guideLabel(keys)
    shortcut.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    shortcut.alignment = .right
    shortcut.widthAnchor.constraint(equalToConstant: 120).isActive = true
    let row = NSStackView(views: [icon, text, shortcut])
    row.distribution = .fill
    row.alignment = .top
    row.spacing = 12
    return row
}
