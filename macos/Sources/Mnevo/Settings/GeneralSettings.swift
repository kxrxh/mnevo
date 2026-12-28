import AppKit

extension SettingsWindowController {
    // MARK: - Login state

    func updateLaunchAtLogin(
        enabled: Bool, note: String, canChange: Bool = true, needsApproval: Bool = false
    ) {
        launchAtLoginEnabled = enabled
        launchAtLoginCanChange = canChange
        launchAtLoginNeedsApproval = needsApproval
        loginStatus?.stringValue = note
        loginStatus?.isHidden = note.isEmpty
        refresh()
    }

    // MARK: - Automatic paste

    func updatePasteAccess(_ available: Bool, waiting: Bool = false) {
        let needsSetup = settings.pasteOnSelect && !available
        if waiting {
            pasteNote.stringValue =
                "Enable Mnevo in Accessibility. If it’s already on, remove it and add this copy again. Mnevo will restart after approval."
        } else if needsSetup {
            pasteNote.stringValue =
                "Allow Mnevo in Accessibility. If it’s already on after an update, remove it with − and add the current app again. You can still paste with ⌘V."
        } else {
            pasteNote.stringValue =
                "Click an item or press Return or ⌘1–9 to paste it into the previous app."
        }
        restartForPasteButton.superview?.isHidden = !needsSetup
        restartForPasteButton.isHidden = waiting
    }

    @objc func openAccessibility() { onOpenAccessibility?() }

    @objc func restartForPaste() {
        do {
            try onRestartForPaste?()
        } catch {
            showPageError(error.localizedDescription, on: "general")
        }
    }

    // MARK: - Page construction

    func shortcutRow(_ title: String, key: String, value: KeyboardShortcut?) -> NSView {
        let recorder = ShortcutRecorder(shortcut: value, name: title)
        recorder.onShortcut = { [weak self] shortcut in self?.changeShortcut(key, to: shortcut) }
        recorder.onRecording = { [weak self] active in self?.onRecordingChanged?(active) }
        switch key {
        case "open":
            recorder.toolTip = "Open clipboard history. Click to change this shortcut."
        default:
            recorder.toolTip = "Delete the selected history item. Click to change this shortcut."
        }
        recorders[key] = recorder
        let clearImage =
            NSImage(
                systemSymbolName: "xmark.circle.fill",
                accessibilityDescription: "Clear \(title) shortcut"
            ) ?? NSImage()
        let clearButton = NSButton(
            image: clearImage, target: self, action: #selector(clearShortcut(_:)))
        clearButton.identifier = NSUserInterfaceItemIdentifier(key)
        clearButton.isBordered = false
        clearButton.toolTip = "Disable \(title.lowercased()) shortcut"
        clearButton.setAccessibilityLabel("Clear \(title) shortcut")
        clearButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        shortcutClearButtons[key] = clearButton
        let controls = NSStackView(views: [recorder, clearButton])
        controls.spacing = 8
        recorder.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row(title + ":", controls)
    }

    func generalPage() -> NSViewController {
        let launchAtLoginCheckbox = checkbox("Launch at login", key: "launchAtLogin")
        launchAtLoginCheckbox.allowsMixedState = true
        let loginStatusLabel = label("", secondary: true)
        loginStatusLabel.identifier = NSUserInterfaceItemIdentifier("loginItemStatus")
        loginStatusLabel.maximumNumberOfLines = 2
        loginStatusLabel.isHidden = true
        loginStatus = loginStatusLabel

        let loginItemsSettingsButton = NSButton(
            title: "Open Login Items Settings", target: self,
            action: #selector(openLoginItemsSettings))
        loginItemsSettingsButton.bezelStyle = .rounded
        loginItemsSettingsButton.identifier = NSUserInterfaceItemIdentifier("loginItemsSettings")
        loginItemsSettingsButton.toolTip = "Approve Mnevo in macOS Login Items."
        loginItemsSettingsButton.setContentHuggingPriority(.required, for: .horizontal)
        loginItemsButton = loginItemsSettingsButton
        let loginItemsGroup = NSStackView(views: [loginItemsSettingsButton, NSView()])
        loginItemsGroup.identifier = NSUserInterfaceItemIdentifier("loginItemsAction")
        loginItemsGroup.isHidden = true

        openShortcutIssue.identifier = NSUserInterfaceItemIdentifier("openShortcutIssue")
        openShortcutIssue.font = .systemFont(ofSize: 12)
        openShortcutIssue.textColor = .systemRed
        openShortcutIssue.maximumNumberOfLines = 2
        let issueRow = row("", openShortcutIssue)
        issueRow.isHidden = true
        openShortcutIssueRow = issueRow

        let menuBarCheckbox = checkbox("Show menu-bar icon", key: "showMenuBarIcon")
        menuBarCheckbox.toolTip =
            "Hide the icon without quitting. Reopen Mnevo from Finder to reach Settings."
        let hoverPreviewCheckbox = checkbox("Preview after a pause", key: "hoverPreview")
        hoverPreviewCheckbox.toolTip =
            "Hold the pointer still over a history item to open its preview."
        pasteNote.font = .systemFont(ofSize: 12)
        pasteNote.textColor = .secondaryLabelColor
        restartForPasteButton.title = "Restart Mnevo"
        restartForPasteButton.identifier = NSUserInterfaceItemIdentifier("restartForPaste")
        restartForPasteButton.bezelStyle = .rounded
        restartForPasteButton.target = self
        restartForPasteButton.action = #selector(restartForPaste)
        restartForPasteButton.setContentHuggingPriority(.required, for: .horizontal)
        let access = NSButton(
            title: "Open Accessibility", target: self, action: #selector(openAccessibility))
        access.identifier = NSUserInterfaceItemIdentifier("openAccessibility")
        access.bezelStyle = .rounded
        let restartRow = NSStackView(views: [access, restartForPasteButton, NSView()])
        updatePasteAccess(true)

        return page(
            [
                group([
                    heading("Startup"),
                    menuBarCheckbox,
                    checkbox("Open history at startup", key: "openHistoryOnLaunch"),
                    launchAtLoginCheckbox,
                    loginStatusLabel,
                    loginItemsGroup,
                    label("Icon hidden? Reopen Mnevo from Finder for Settings.", secondary: true),
                ]),
                separator(),
                group([
                    heading("Selection"),
                    checkbox("Paste automatically on selection", key: "pasteOnSelect"),
                    pasteNote,
                    restartRow,
                ]),
                separator(),
                group([
                    heading("Shortcuts"),
                    label(
                        "Click a shortcut, then press new keys. Escape cancels.", secondary: true),
                    shortcutRow("Open history", key: "open", value: settings.openShortcut),
                    issueRow,
                    shortcutRow("Delete", key: "delete", value: settings.deleteShortcut),
                ]),
                separator(),
                group([
                    heading("Hover preview"),
                    hoverPreviewCheckbox,
                    slider("hoverDelay", minimum: 1, maximum: 5, step: 0.5, title: "Delay"),
                    label("Moving the pointer restarts the delay.", secondary: true),
                ]),
            ], key: "general", spacing: 12)
    }

    // MARK: - Actions and control refresh

    func changeShortcut(_ key: String, to value: KeyboardShortcut?) {
        var candidate = settings
        switch key {
        case "open": candidate.openShortcut = value
        case "delete": candidate.deleteShortcut = value
        default: return
        }
        apply(candidate)
    }

    @objc func clearShortcut(_ sender: NSButton) {
        changeShortcut(sender.identifier?.rawValue ?? "", to: nil)
    }

    @objc func openLoginItemsSettings() {
        onOpenLoginItemsSettings?()
    }

    func refreshGeneralControls() {
        recorders["open"]?.shortcut = settings.openShortcut
        recorders["delete"]?.shortcut = settings.deleteShortcut

        let shortcuts = [
            ("open", settings.openShortcut),
            ("delete", settings.deleteShortcut),
        ]
        for (key, value) in shortcuts {
            shortcutClearButtons[key]?.isEnabled = value != nil
        }

        checkboxes["hoverPreview"]?.state = settings.hoverPreview ? .on : .off
        checkboxes["useCustomBackground"]?.state = settings.useCustomBackground ? .on : .off
        checkboxes["showThumbnails"]?.state = settings.showThumbnails ? .on : .off
        checkboxes["showMenuBarIcon"]?.state = settings.showMenuBarIcon ? .on : .off
        checkboxes["openHistoryOnLaunch"]?.state = settings.openHistoryOnLaunch ? .on : .off
        checkboxes["pasteOnSelect"]?.state = settings.pasteOnSelect ? .on : .off
        checkboxes["launchAtLogin"]?.state =
            launchAtLoginNeedsApproval ? .mixed : (launchAtLoginEnabled ? .on : .off)
        checkboxes["launchAtLogin"]?.isEnabled = launchAtLoginCanChange
        loginStatus?.isHidden =
            (loginStatus?.stringValue.isEmpty ?? true)
            || (launchAtLoginCanChange && !launchAtLoginNeedsApproval)
        checkboxes["launchAtLogin"]?.toolTip = loginStatus?.stringValue
        loginItemsButton?.isEnabled = launchAtLoginCanChange && onOpenLoginItemsSettings != nil
        loginItemsButton?.superview?.isHidden = !launchAtLoginNeedsApproval

        sliders["hoverDelay"]?.doubleValue = settings.hoverDelay
        sliderLabels["hoverDelay"]?.stringValue = String(format: "%.1f s", settings.hoverDelay)
        sliders["hoverDelay"]?.isEnabled = settings.hoverPreview
    }
}
