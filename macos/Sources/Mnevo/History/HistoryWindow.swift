import AppKit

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
            self?.copyAfterSearch = false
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
            separator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -5),
            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -9),
            footer.heightAnchor.constraint(equalToConstant: 22),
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
        panel.minSize = NSSize(width: 420, height: 148)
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
        table.shortcutHandler = { [weak self] event in self?.handleLocalShortcut(event) ?? false }
        table.copySelection = { [weak self] in self?.copySelected(nil) }
        table.deleteSelection = { [weak self] in self?.deleteSelected(nil) }
        table.rowMenu = { [weak self] _ in
            guard let self, self.canUseSelection else { return nil }
            self.closePreview()
            return self.selectionMenu()
        }
        table.hover = { [weak self] row in
            guard let self, self.settings.hoverPreview, !self.storageOperationPending,
                !self.restoring, self.snippetEditor == nil
            else { return }
            self.hoverRow(row, delay: self.settings.hoverDelay)
        }
        table.didScroll = { [weak self] in self?.closePreview() }
        table.previewSelection = { [weak self] in
            guard let self, self.rows.indices.contains(self.table.selectedRow) else { return }
            self.hoverRow(self.table.selectedRow, delay: 0, focus: true)
        }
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
            title: "Clear History…", target: self, action: #selector(clearHistory(_:)))
        clearButton = clearHistoryButton
        clearHistoryButton.isBordered = false
        clearHistoryButton.font = .systemFont(ofSize: 12)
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
        for button in [clearHistoryButton, newest, older] {
            button.isBordered = false
            button.font = .systemFont(ofSize: 12)
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        newest.isHidden = true
        older.isHidden = true
        message.stringValue = "Return to copy · ⌘V to paste"
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 11)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        message.setContentHuggingPriority(.defaultLow, for: .horizontal)
        message.alignment = .right
        let footer = NSStackView(views: [clearHistoryButton, newest, older, message])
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

        copyAfterSearch = false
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
        }
        cursor = nil

        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        search.selectText(nil)
        reload()
    }

    func historyScreen(at point: NSPoint?) -> NSScreen? {
        if let point, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return screen
        }
        return panel?.screen ?? NSScreen.main
    }

    func resizeHistoryToContents() {
        let contentHeight = rows.reduce(CGFloat(90)) {
            $0 + ($1.hasThumbnail && settings.showThumbnails ? 64 : 30)
        }

        let visible = historyScreen(at: pendingHistoryPoint)?.visibleFrame
        let maxHeight = min(640, (visible?.height ?? 800) - 60)
        let height = min(maxHeight, max(148, contentHeight))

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
