import AppKit

private final class FooterControls: NSStackView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let ink = (arrangedSubviews.first as? NSButton)?.contentTintColor ?? .labelColor
        let outline = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        ink.withAlphaComponent(0.035).setFill()
        outline.fill()
        if arrangedSubviews.count == 2 {
            outline.move(to: NSPoint(x: bounds.midX, y: 6))
            outline.line(to: NSPoint(x: bounds.midX, y: bounds.maxY - 6))
        }
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        ink.withAlphaComponent(contrast ? 0.6 : 0.16).setStroke()
        outline.stroke()
    }
}

extension AppDelegate {
    // MARK: - Window construction

    func setupWindow() {
        observeHistoryDisplayOptions()
        configureHistoryPanel()

        let surface = AppearanceSurface()
        surface.apply(settings)
        panel.contentView = surface
        let content = surface.content
        (panel as? HistoryPanel)?.onHide = { [weak self] in
            self?.cancelCopy()
            self?.closePreview()
            self?.releaseThumbnails()
            self?.snippetEditor?.cancel(nil)
        }
        panel.acceptsMouseMovedEvents = true
        panel.delegate = self

        let header = makeHistoryHeader()
        let scrollView = makeHistoryScrollView()
        let emptyState = makeHistoryEmptyState()
        content.addSubview(emptyState)

        let separator = NSBox()
        separator.boxType = .separator
        let footer = makeHistoryFooter()

        for view in [header, scrollView, separator, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            emptyState.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            emptyState.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            emptyState.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            emptyLabel.widthAnchor.constraint(equalTo: emptyState.widthAnchor),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            header.heightAnchor.constraint(equalToConstant: 28),
            optionsButton.widthAnchor.constraint(equalToConstant: 24),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            separator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -9),
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -9),
            footer.heightAnchor.constraint(equalToConstant: 28),
        ])
        applyAppearance()
        updateHistoryStatus()
    }

    private func observeHistoryDisplayOptions() {
        if accessibilityObserver == nil {
            accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.applyAppearance()
                self.previewPane?.applyAppearance(self.settings)
            }
        }
    }

    private func configureHistoryPanel() {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        panel = HistoryPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: min(640, screenHeight - 60)),
            styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        panel.title = preview ? "Mnevo Preview — Recording Off" : "Mnevo"
        panel.appearance = settings.nsAppearance
        panel.minSize = NSSize(width: 420, height: 158)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = true
        panel.level = .floating
        panel.center()
    }

    // MARK: - History views

    private func makeHistoryHeader() -> NSStackView {
        search.placeholderString = "Search…"
        search.font = .systemFont(ofSize: 14)
        search.focusRingType = .none
        search.delegate = self
        search.target = self
        search.action = #selector(searchChanged(_:))
        search.sendsSearchStringImmediately = true
        search.setAccessibilityLabel("Search clipboard history")
        optionsButton.image = NSImage(
            systemSymbolName: "ellipsis.circle", accessibilityDescription: "More options")
        optionsButton.isBordered = false
        optionsButton.target = self
        optionsButton.action = #selector(openOptions(_:))
        optionsButton.toolTip = "More options"
        let header = NSStackView(views: [search, optionsButton])
        header.orientation = .horizontal
        header.spacing = 10
        return header
    }

    private func makeHistoryScrollView() -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("entry"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.backgroundColor = .clear
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(copySelected(_:))
        table.shortcutHandler = { [weak self] event in self?.handleTableKey(event) ?? false }
        table.copySelection = { [weak self] in self?.copySelected(nil) }
        table.deleteSelection = { [weak self] in self?.deleteSelected(nil) }
        table.rowMenu = { [weak self] _ in
            guard let self, self.canUseSelection else { return nil }
            self.closePreview()
            return self.selectionMenu()
        }
        table.hover = { [weak self] row in self?.hoverRow(row) }
        table.didScroll = { [weak self] in self?.closePreview() }
        table.setAccessibilityLabel("Clipboard history entries")
        scrollView.documentView = table
        return scrollView
    }

    private func makeHistoryEmptyState() -> NSStackView {
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byTruncatingTail
        retryButton.target = self
        retryButton.action = #selector(retryHistory(_:))
        retryButton.bezelStyle = .rounded
        retryButton.identifier = NSUserInterfaceItemIdentifier("retryHistory")
        retryButton.isHidden = true
        let emptyState = NSStackView(views: [emptyLabel, retryButton])
        emptyState.orientation = .vertical
        emptyState.alignment = .centerX
        emptyState.spacing = 8
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        return emptyState
    }

    private func makeHistoryFooter() -> NSStackView {
        let clearHistoryButton = NSButton(
            title: "Clear History", target: self, action: #selector(clearHistory(_:)))
        clearButton = clearHistoryButton
        clearHistoryButton.toolTip =
            "Remove unpinned clipboard items. Pinned items are kept. You will be asked to confirm."
        newest.target = self
        newest.action = #selector(newestPage(_:))
        newest.identifier = NSUserInterfaceItemIdentifier("newestHistory")
        newest.toolTip = "Show the newest matching items"
        older.target = self
        older.action = #selector(olderPage(_:))
        older.identifier = NSUserInterfaceItemIdentifier("olderHistory")
        older.toolTip = "Show the next page of older matching items"
        for (button, symbol) in [
            (clearHistoryButton, "trash"), (newest, "chevron.backward.2"),
            (older, "chevron.forward"),
        ] {
            button.bezelStyle = .accessoryBarAction
            button.showsBorderOnlyWhileMouseInside = true
            button.font = .systemFont(ofSize: 12)
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.symbolConfiguration = NSImage.SymbolConfiguration(
                pointSize: 12, weight: .regular)
            button.imagePosition = button === clearHistoryButton ? .imageLeading : .imageOnly
            button.setAccessibilityLabel(button.title)
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            button.widthAnchor.constraint(equalToConstant: button === clearHistoryButton ? 114 : 34)
                .isActive = true
        }
        let clear = FooterControls(views: [clearHistoryButton])
        let pages = FooterControls(views: [newest, older])
        clear.widthAnchor.constraint(equalTo: clearHistoryButton.widthAnchor).isActive = true
        pages.widthAnchor.constraint(equalTo: newest.widthAnchor, multiplier: 2).isActive = true
        pages.spacing = 0
        pagingControls = pages
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 11)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        message.setContentHuggingPriority(.defaultLow, for: .horizontal)
        message.alignment = .right
        let footer = NSStackView(views: [clear, pages, message])
        footer.orientation = .horizontal
        footer.distribution = .fill
        footer.spacing = 10
        return footer
    }

    // MARK: - Presentation and sizing

    @objc func showHistory(_ sender: Any?) {
        showHistory(at: nil)
    }

    func showHistory(at point: NSPoint?) {
        guard !focusModalWindow() else { return }

        cancelCopy()
        pendingHistoryRow = 0
        pendingHistoryPoint = point

        if let point, let visible = historyScreen(at: point)?.visibleFrame {
            let size = NSSize(width: CGFloat(settings.popupWidth), height: panel.frame.height)
            panel.setFrame(
                HistoryPanel.frame(at: point, size: size, within: visible), display: false)
        }
        if let front = NSWorkspace.shared.frontmostApplication,
            front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            previousApp = front
        } else if !panel.isVisible {
            previousApp = nil
        }
        cursor = nil

        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(table)
        reload(immediate: true)
    }

    func historyScreen(at point: NSPoint?) -> NSScreen? {
        if let point, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return screen
        }
        return panel?.screen ?? NSScreen.main
    }

    func resizeHistoryToContents() {
        let contentHeight = rows.reduce(CGFloat(100)) {
            $0 + ($1.hasThumbnail && settings.showThumbnails ? 64 : 30)
        }

        let visible = historyScreen(at: pendingHistoryPoint)?.visibleFrame
        let maxHeight = min(640, (visible?.height ?? 800) - 60)
        let height = min(maxHeight, max(panel.minSize.height, contentHeight))

        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        if let visible {
            let point = pendingHistoryPoint ?? NSPoint(x: frame.minX, y: frame.maxY)
            frame = HistoryPanel.frame(at: point, size: frame.size, within: visible)
        }

        pendingHistoryPoint = nil
        panel.setFrame(frame, display: true)
    }
}
