import AppKit

final class PreviewPane: NSPanel {
    let surface = AppearanceSurface()
    let image = NSImageView()
    let text = NSTextView()
    let scroll = NSScrollView()
    let details = NSTextField(wrappingLabelWithString: "")

    var onEscape: (() -> Void)?

    // MARK: - Window lifecycle

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        let owner = parent
        onEscape?()
        owner?.makeKeyAndOrderFront(nil)
    }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 480),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Item preview"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = true
        level = .floating
        appearance = NSAppearance(named: .darkAqua)
        contentView = surface
        surface.apply(AppSettings())
        let content = surface.content

        image.imageScaling = .scaleProportionallyDown
        image.imageAlignment = .alignTop
        // The image must shrink inside the pane rather than enlarge its window.
        image.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        image.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        image.setAccessibilityLabel("Image preview")

        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.drawsBackground = false
        text.font = .systemFont(ofSize: 14)
        text.textColor = .labelColor
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel("Text preview")

        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true

        details.font = .systemFont(ofSize: 12)
        details.textColor = .secondaryLabelColor
        details.maximumNumberOfLines = 3
        details.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        details.setContentCompressionResistancePriority(.required, for: .vertical)

        let separator = NSBox()
        separator.boxType = .separator
        for view in [image, scroll, separator, details] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            image.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            image.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            image.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            image.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: image.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: image.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: image.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: image.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: image.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: image.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: details.topAnchor, constant: -8),
            details.leadingAnchor.constraint(equalTo: image.leadingAnchor),
            details.trailingAnchor.constraint(equalTo: image.trailingAnchor),
            details.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
        ])
    }

    // MARK: - Content and appearance

    func applyAppearance(_ settings: AppSettings) {
        appearance = settings.nsAppearance
        surface.apply(settings)
        text.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        text.textColor = settings.bodyColor
        details.textColor = settings.secondaryTextColor
        styleDetails()
    }

    func show(entry: HistoryEntry, info: PreviewInfo?, bytes: Data?, beside parent: NSPanel) {
        image.image = nil
        text.string = ""

        let isImage = info?.kind == "image"
        image.isHidden = !isImage
        scroll.isHidden = isImage
        if isImage, let bytes {
            image.image = NSImage(data: bytes)
        } else {
            text.string = bytes.map { String(decoding: $0, as: UTF8.self) } ?? entry.title
        }
        text.scrollToBeginningOfDocument(nil)

        updateDetails(entry: entry, info: info)

        let visibleFrame =
            parent.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? parent.frame
        let width = min(400, visibleFrame.width - 16)
        details.preferredMaxLayoutWidth = max(0, width - 32)
        var desiredHeight = max(480, parent.frame.height)
        if isImage, let size = image.image?.size, size.width > 0, size.height > 0 {
            let scale = min(1, max(0, width - 32) / size.width)
            let footerHeight = ceil(details.intrinsicContentSize.height) + 1 + 8 + 8
            desiredHeight = max(480, 16 + ceil(size.height * scale) + 8 + footerHeight)
        }
        let height = min(desiredHeight, visibleFrame.height - 16)
        var x = parent.frame.minX - width - 8
        if x < visibleFrame.minX + 8 { x = parent.frame.maxX + 8 }
        x = max(visibleFrame.minX + 8, min(x, visibleFrame.maxX - width - 8))
        let y = max(
            visibleFrame.minY + 8, min(parent.frame.maxY - height, visibleFrame.maxY - height - 8))
        setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)

        if self.parent == nil { parent.addChildWindow(self, ordered: .above) }
        orderFront(nil)
    }

    func dismiss() {
        parent?.removeChildWindow(self)
        orderOut(nil)

        image.image = nil
        text.string = ""
        details.stringValue = ""
        details.setAccessibilityValue("")
    }

    // MARK: - Compact source app metadata

    private func updateDetails(entry: HistoryEntry, info: PreviewInfo?) {
        let originalSizeText = ByteCountFormatter.string(
            fromByteCount: entry.rawBytes, countStyle: .file)
        let storedSizeText = ByteCountFormatter.string(
            fromByteCount: entry.storedBytes, countStyle: .file)
        let sizeText = "\(entry.kind) · \(originalSizeText) (stored: \(storedSizeText))"
        let metadata = NSMutableAttributedString(string: sizeText)
        let source = info?.detail ?? ""
        if !source.isEmpty {
            metadata.append(NSAttributedString(string: "\n"))
            if let icon = sourceAppIcon(for: source) {
                let attachment = NSTextAttachment()
                attachment.image = icon
                attachment.bounds = NSRect(x: 0, y: -2, width: 14, height: 14)
                metadata.append(NSAttributedString(attachment: attachment))
                metadata.append(NSAttributedString(string: " "))
            }
            metadata.append(NSAttributedString(string: source))
        }
        details.attributedStringValue = metadata
        styleDetails()
        details.setAccessibilityValue(sizeText + (source.isEmpty ? "" : "\n\(source)"))
    }

    private func styleDetails() {
        let metadata = NSMutableAttributedString(attributedString: details.attributedStringValue)
        metadata.addAttributes(
            [
                .font: details.font ?? .systemFont(ofSize: 12),
                .foregroundColor: details.textColor ?? .secondaryLabelColor,
            ],
            range: NSRange(location: 0, length: metadata.length))
        details.attributedStringValue = metadata
    }

    private func sourceAppIcon(for detail: String) -> NSImage? {
        // Existing history stores the display name before dimensions, without a bundle identifier.
        let name = detail.components(separatedBy: " · ").first ?? ""
        guard !name.isEmpty, !name.contains("/") else { return nil }
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName == name
        }),
            let url = app.bundleURL, let icon = bundleIcon(at: url)
        {
            return icon
        }

        let folders =
            FileManager.default.urls(
                for: .applicationDirectory,
                in: [.userDomainMask, .localDomainMask, .systemDomainMask])
            + [URL(fileURLWithPath: "/System/Library/CoreServices", isDirectory: true)]
        for folder in folders {
            for directory in [
                folder, folder.appendingPathComponent("Utilities", isDirectory: true),
            ] {
                let app = directory.appendingPathComponent(name).appendingPathExtension("app")
                if let icon = bundleIcon(at: app) { return icon }
            }
        }
        return nil
    }

    private func bundleIcon(at url: URL) -> NSImage? {
        // Read bundle resources directly: IconServices can block the preview for minutes.
        guard let bundle = Bundle(url: url) else { return nil }
        if let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
            let resource = bundle.urlForImageResource(NSImage.Name(name)),
            let image = NSImage(contentsOf: resource)
        {
            return image
        }
        if let name = bundle.object(forInfoDictionaryKey: "CFBundleIconName") as? String {
            return bundle.image(forResource: NSImage.Name(name))
        }
        return nil
    }
}
