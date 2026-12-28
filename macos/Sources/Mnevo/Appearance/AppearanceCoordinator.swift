import AppKit

extension AppDelegate {
    func applyAppearance() {
        guard let panel else { return }

        panel.appearance = settings.nsAppearance
        (panel.contentView as? AppearanceSurface)?.apply(settings)
        var frame = panel.frame
        frame.size.width = CGFloat(settings.popupWidth)
        if let screen = panel.screen?.visibleFrame {
            frame.origin.x = min(max(screen.minX, frame.origin.x), screen.maxX - frame.width)
        }
        panel.setFrame(frame, display: true)
        search.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        message.textColor = settings.secondaryTextColor
        emptyLabel.textColor = settings.secondaryTextColor
        for button in [clearButton, newest, older] {
            button?.contentTintColor = settings.bodyColor
            button?.superview?.needsDisplay = true
        }
        table.reloadData()
        if !rows.isEmpty {
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }
    }
}
