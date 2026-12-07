import AppKit

final class HistoryPanel: NSPanel {
    var onHide: (() -> Void)?
    override func orderOut(_ sender: Any?) { onHide?(); super.orderOut(sender) }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

final class SelectionRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor(calibratedRed: 0.10, green: 0.40, blue: 0.82, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7).fill()
    }
}

final class ClipCell: NSTableCellView {
    let titleLabel = NSTextField(labelWithString: "")
    let shortcutLabel = NSTextField(labelWithString: "")
    let thumbnailView = NSImageView()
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
            titleLabel.trailingAnchor.constraint(equalTo: shortcutLabel.leadingAnchor, constant: -12),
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
            titleLabel.textColor = selected ? .white : .labelColor
            shortcutLabel.textColor = selected ? .white.withAlphaComponent(0.85) : .secondaryLabelColor
        }
    }
    func configure(_ entry: Entry, shortcut: Int, image: NSImage?) {
        titleLabel.stringValue = entry.title.isEmpty ? entry.kind : entry.title
        titleLabel.isHidden = entry.has_thumbnail
        thumbnailView.isHidden = !entry.has_thumbnail
        thumbnailView.image = image ?? NSImage(systemSymbolName: "photo", accessibilityDescription: "Image preview")
        shortcutLabel.stringValue = shortcut <= 9 ? "⌘ \(shortcut)" : ""
        setAccessibilityLabel("\(entry.kind): \(entry.title)")
        toolTip = entry.title
    }
}
