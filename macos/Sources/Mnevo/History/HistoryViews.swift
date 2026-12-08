import AppKit

final class HistoryPanel: NSPanel {
    // The desired anchor is the top-left corner in AppKit's global coordinates.
    static func frame(at point: NSPoint, size: NSSize, within visibleFrame: NSRect) -> NSRect {
        let area = visibleFrame.insetBy(dx: 8, dy: 8)
        let fitted = NSSize(
            width: min(size.width, area.width), height: min(size.height, area.height))
        let x = min(max(point.x, area.minX), area.maxX - fitted.width)
        let y = min(max(point.y - fitted.height, area.minY), area.maxY - fitted.height)
        return NSRect(origin: NSPoint(x: x, y: y), size: fitted)
    }

    var onHide: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        onHide?()
        super.orderOut(sender)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

final class SelectionRow: NSTableRowView {
    var selectionColor = NSColor(calibratedRed: 0.10, green: 0.40, blue: 0.82, alpha: 1)

    // The custom selection fill stays visible while the search field has focus.
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && selectionHighlightStyle != .none ? .emphasized : .normal
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        selectionColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7).fill()
    }
}

final class ClipCell: NSTableCellView {
    let titleLabel = NSTextField(labelWithString: "")
    let shortcutLabel = NSTextField(labelWithString: "")
    let thumbnailView = NSImageView()
    var selectionInk: NSColor = .white
    var bodyInk: NSColor = .labelColor
    var secondaryInk: NSColor = .secondaryLabelColor

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { thumbnailView.image = nil }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = .systemFont(ofSize: 14)
        titleLabel.lineBreakMode = .byTruncatingMiddle

        shortcutLabel.font = .systemFont(ofSize: 13, weight: .medium)
        shortcutLabel.alignment = .right

        thumbnailView.imageScaling = .scaleProportionallyDown
        thumbnailView.imageAlignment = .alignLeft

        for view in [titleLabel, shortcutLabel, thumbnailView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(
                equalTo: shortcutLabel.leadingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            shortcutLabel.widthAnchor.constraint(equalToConstant: 44),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbnailView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            thumbnailView.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbnailView.widthAnchor.constraint(equalToConstant: 150),
            thumbnailView.heightAnchor.constraint(equalToConstant: 52),
        ])

        textField = titleLabel
        imageView = thumbnailView
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let selected = backgroundStyle == .emphasized
            titleLabel.textColor = selected ? selectionInk : bodyInk
            shortcutLabel.textColor = selected ? selectionInk : secondaryInk
        }
    }

    func configure(_ entry: HistoryEntry, shortcut: Int, image: NSImage?, settings: AppSettings) {
        selectionInk = settings.accentColor.mnevoContrastingText
        bodyInk = settings.bodyColor
        secondaryInk = settings.secondaryTextColor
        thumbnailView.contentTintColor = bodyInk
        titleLabel.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        shortcutLabel.font = .systemFont(ofSize: CGFloat(settings.fontSize - 1), weight: .medium)

        let selected = backgroundStyle == .emphasized
        titleLabel.textColor = selected ? selectionInk : bodyInk
        shortcutLabel.textColor = selected ? selectionInk : secondaryInk

        titleLabel.stringValue = entry.title.isEmpty ? entry.kind : entry.title
        titleLabel.isHidden = entry.hasThumbnail && settings.showThumbnails
        thumbnailView.isHidden = !entry.hasThumbnail || !settings.showThumbnails
        thumbnailView.image =
            image ?? NSImage(systemSymbolName: "photo", accessibilityDescription: "Image preview")
        shortcutLabel.stringValue = shortcut <= 9 ? "⌘ \(shortcut)" : ""
        setAccessibilityLabel("\(entry.kind): \(entry.title)")
        toolTip = entry.title
    }
}
