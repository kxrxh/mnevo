import AppKit

extension SettingsWindowController {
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

    func shortcutRow(_ title: String, key: String, value: KeyboardShortcut?) -> NSView {
        let recorder = ShortcutRecorder(shortcut: value, name: title)
        recorder.onShortcut = { [weak self] shortcut in self?.changeShortcut(key, to: shortcut) }
        recorder.onRecording = { [weak self] active in self?.onRecordingChanged?(active) }
        switch key {
        case "open":
            recorder.toolTip =
                "Open history, choose an item to copy, then paste with ⌘V. Click to change this shortcut."
        case "preview":
            recorder.toolTip =
                "Select a history row, then use this shortcut to preview. Click to change it."
        default:
            recorder.toolTip = "Delete the selected history item. Click to change this shortcut."
        }
        recorders[key] = recorder
        let clearImage =
            NSImage(
                systemSymbolName: "xmark.circle.fill",
                accessibilityDescription: "Clear \(title) shortcut"
            ) ?? NSImage()
        let clear = NSButton(image: clearImage, target: self, action: #selector(clearShortcut(_:)))
        clear.identifier = NSUserInterfaceItemIdentifier(key)
        clear.isBordered = false
        clear.toolTip = "Disable \(title.lowercased()) shortcut"
        clear.setAccessibilityLabel("Clear \(title) shortcut")
        clear.widthAnchor.constraint(equalToConstant: 24).isActive = true
        shortcutClearButtons[key] = clear
        let group = NSStackView(views: [recorder, clear])
        group.spacing = 8
        recorder.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row(title + ":", group)
    }

    func generalPage() -> NSViewController {
        let login = checkbox("Launch at login", key: "launchAtLogin")
        login.allowsMixedState = true
        let status = label("", secondary: true)
        status.identifier = NSUserInterfaceItemIdentifier("loginItemStatus")
        status.maximumNumberOfLines = 2
        status.isHidden = true
        loginStatus = status
        let loginItems = NSButton(
            title: "Open Login Items Settings…", target: self,
            action: #selector(openLoginItemsSettings))
        loginItems.bezelStyle = .rounded
        loginItems.identifier = NSUserInterfaceItemIdentifier("loginItemsSettings")
        loginItems.toolTip = "Approve Mnevo in macOS Login Items."
        loginItems.setContentHuggingPriority(.required, for: .horizontal)
        loginItemsButton = loginItems
        let loginItemsGroup = NSStackView(views: [loginItems, NSView()])
        loginItemsGroup.identifier = NSUserInterfaceItemIdentifier("loginItemsAction")
        loginItemsGroup.isHidden = true
        openShortcutIssue.identifier = NSUserInterfaceItemIdentifier("openShortcutIssue")
        openShortcutIssue.font = .systemFont(ofSize: 12)
        openShortcutIssue.textColor = .systemRed
        openShortcutIssue.maximumNumberOfLines = 2
        let issueRow = row("", openShortcutIssue)
        issueRow.isHidden = true
        openShortcutIssueRow = issueRow
        let icon = checkbox("Show menu-bar icon", key: "showMenuBarIcon")
        icon.toolTip = "Hide the icon without quitting. Reopen Mnevo from Finder to reach Settings."
        let hover = checkbox("Preview after a pause", key: "hoverPreview")
        hover.toolTip = "Hold the pointer still over a history item to open its preview."
        return page(
            [
                group([
                    heading("Startup"),
                    icon,
                    checkbox("Open history at startup", key: "openHistoryOnLaunch"),
                    login,
                    status,
                    loginItemsGroup,
                    label("Icon hidden? Reopen Mnevo from Finder for Settings.", secondary: true),
                ]),
                separator(),
                group([
                    heading("Shortcuts"),
                    label(
                        "Click a shortcut, then press new keys. Escape cancels.", secondary: true),
                    shortcutRow("Open history", key: "open", value: settings.openShortcut),
                    issueRow,
                    shortcutRow("Preview", key: "preview", value: settings.previewShortcut),
                    shortcutRow("Delete", key: "delete", value: settings.deleteShortcut),
                ]),
                separator(),
                group([
                    heading("Hover preview"),
                    hover,
                    slider("hoverDelay", minimum: 1, maximum: 5, step: 0.5, title: "Delay"),
                    label("Moving the pointer restarts the delay.", secondary: true),
                ]),
            ], key: "general", spacing: 12)
    }

    func changeShortcut(_ key: String, to value: KeyboardShortcut?) {
        var candidate = settings
        switch key {
        case "open": candidate.openShortcut = value
        case "preview": candidate.previewShortcut = value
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
        recorders["preview"]?.shortcut = settings.previewShortcut
        recorders["delete"]?.shortcut = settings.deleteShortcut
        let shortcuts = [
            ("open", settings.openShortcut),
            ("preview", settings.previewShortcut),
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
