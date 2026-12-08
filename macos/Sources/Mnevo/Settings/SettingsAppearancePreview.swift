import AppKit

final class SettingsAppearancePreview: NSView {
    let surface = AppearanceSurface()
    private let search = NSTextField(labelWithString: "Search…")
    private let icon = NSImageView()
    private let selection = NSView()
    private let title = NSTextField(labelWithString: "A saved clipboard item")
    private let shortcut = NSTextField(labelWithString: "⌘ 1")
    private let other = NSTextField(labelWithString: "Text, images and files")

    // MARK: - Sample layout

    init() {
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier("appearancePreview")
        setAccessibilityLabel("Appearance preview with sample clipboard items")
        toolTip = "Sample content. Appearance changes apply immediately."
        surface.identifier = NSUserInterfaceItemIdentifier("appearancePreviewSurface")
        surface.frame = bounds
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)

        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        let header = NSStackView(views: [icon, search])
        header.spacing = 6
        icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 14).isActive = true

        selection.wantsLayer = true
        selection.layer?.cornerRadius = 7
        title.identifier = NSUserInterfaceItemIdentifier("appearancePreviewTitle")
        other.identifier = NSUserInterfaceItemIdentifier("appearancePreviewBody")
        for field in [title, shortcut] {
            field.translatesAutoresizingMaskIntoConstraints = false
            selection.addSubview(field)
        }
        title.lineBreakMode = .byTruncatingTail
        shortcut.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            selection.heightAnchor.constraint(equalToConstant: 30),
            title.leadingAnchor.constraint(equalTo: selection.leadingAnchor, constant: 10),
            title.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcut.leadingAnchor, constant: -12),
            title.centerYAnchor.constraint(equalTo: selection.centerYAnchor),
            shortcut.trailingAnchor.constraint(equalTo: selection.trailingAnchor, constant: -10),
            shortcut.centerYAnchor.constraint(equalTo: selection.centerYAnchor),
        ])

        let stack = NSStackView(views: [header, selection, other])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: surface.content.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: surface.content.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: surface.content.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(
                lessThanOrEqualTo: surface.content.bottomAnchor, constant: -8),
        ])
        for view in [header, selection, other] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        heightAnchor.constraint(equalToConstant: 112).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Live appearance

    func apply(_ settings: AppSettings) {
        surface.apply(settings)
        surface.layer?.borderWidth = 1
        surface.effectiveAppearance.performAsCurrentDrawingAppearance {
            surface.layer?.borderColor = NSColor.separatorColor.cgColor
        }

        search.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        search.textColor = settings.secondaryTextColor
        icon.contentTintColor = settings.secondaryTextColor
        other.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        other.textColor = settings.bodyColor

        selection.layer?.backgroundColor = settings.accentColor.cgColor
        title.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        shortcut.font = .systemFont(ofSize: CGFloat(settings.fontSize - 1), weight: .medium)
        title.textColor = settings.accentColor.mnevoContrastingText
        shortcut.textColor = settings.accentColor.mnevoContrastingText
    }
}
