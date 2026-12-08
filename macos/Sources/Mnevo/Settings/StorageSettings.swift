import AppKit

extension SettingsWindowController {
    var isStorageTabSelected: Bool {
        guard let tabs = window?.contentViewController as? NSTabViewController,
            tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex)
        else {
            return false
        }
        return tabs.tabViewItems[tabs.selectedTabViewItemIndex].identifier as? String == "storage"
    }

    func selectStorageTab() {
        guard let tabs = window?.contentViewController as? NSTabViewController,
            let index = tabs.tabViewItems.firstIndex(where: {
                $0.identifier as? String == "storage"
            })
        else {
            return
        }
        if tabs.selectedTabViewItemIndex == index {
            onRefreshStorage?()
        } else {
            tabs.selectedTabViewItemIndex = index
        }
    }

    func updateStorageUsage(_ usage: StorageUsage) {
        func bytes(_ value: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
        }
        storageValues["storageCount"]?.stringValue = NumberFormatter.localizedString(
            from: NSNumber(value: usage.count),
            number: .decimal
        )
        storageValues["storageDiskBytes"]?.stringValue = bytes(usage.diskBytes)
        storageValues["storageRawBytes"]?.stringValue = bytes(usage.rawBytes)
        storageValues["storageStoredBytes"]?.stringValue = bytes(usage.storedBytes)
        let saved = max(0, usage.rawBytes - usage.storedBytes)
        storageValues["storageSavings"]?.stringValue =
            usage.rawBytes > 0
            ? "\(Int((Double(saved) / Double(usage.rawBytes) * 100).rounded()))% · \(bytes(saved))"
            : "—"
    }

    func setStorageBusy(_ busy: Bool, message: String = "", error: String? = nil) {
        if storageBusy && !busy {
            historyLimitField.stringValue = String(settings.historyLimit)
            displayedHistoryLimit = settings.historyLimit
        }
        storageBusy = busy
        for control in storageControls { control.isEnabled = !busy }
        for button in resetButtons { button.isEnabled = !busy }
        storageStatus.stringValue = error ?? message
        storageStatus.textColor = error == nil ? .secondaryLabelColor : .systemRed
        storageStatus.isHidden = storageStatus.stringValue.isEmpty
        if error != nil && isStorageTabSelected {
            window?.contentView?.layoutSubtreeIfNeeded()
            storageStatus.scrollToVisible(storageStatus.bounds)
        }
    }

    func storagePage() -> NSViewController {
        let disk = storageMetric("Disk space", key: "storageDiskBytes")
        disk.toolTip = "Total space used by history, previews and search data."
        let metrics = NSStackView(views: [disk, storageMetric("Saved items", key: "storageCount")])
        metrics.distribution = .fillEqually
        metrics.spacing = 24
        historyLimitField.identifier = NSUserInterfaceItemIdentifier("historyLimit")
        historyLimitField.setAccessibilityLabel("Maximum history items")
        historyLimitField.placeholderString = "0 for Unlimited"
        historyLimitField.font = .systemFont(ofSize: 13)
        historyLimitField.widthAnchor.constraint(equalToConstant: 96).isActive = true
        storageControls.append(historyLimitField)
        let apply = storageButton(
            "Apply", key: "applyHistoryLimit", action: #selector(applyHistoryLimit))
        let limit = NSStackView(views: [label("Maximum items"), NSView(), historyLimitField, apply])
        limit.alignment = .centerY
        limit.spacing = 12
        let refresh = storageButton(
            "Refresh", key: "refreshStorage", action: #selector(refreshStorage))
        let reveal = storageButton(
            "Show in Finder", key: "revealStorage", action: #selector(revealStorage))
        let usageActions = NSStackView(views: [refresh, reveal, NSView()])
        usageActions.spacing = 8
        let compact = storageButton(
            "Free Up Space", key: "compactStorage", action: #selector(compactStorage))
        let clear = storageButton(
            "Clear History…", key: "clearStorage", action: #selector(clearStorage))
        storageStatus.font = .systemFont(ofSize: 12)
        storageStatus.identifier = NSUserInterfaceItemIdentifier("storageStatus")
        storageStatus.isHidden = true
        return page(
            [
                group([metrics, usageActions]),
                separator(),
                group(
                    [
                        heading("Compression"),
                        storageDetail("Before compression", key: "storageRawBytes"),
                        storageDetail("After compression", key: "storageStoredBytes"),
                        storageDetail("Saved", key: "storageSavings"),
                    ], spacing: 6),
                separator(),
                group([
                    heading("History limit"),
                    limit,
                    label("0 = unlimited. Oldest items are removed first.", secondary: true),
                ]),
                separator(),
                group([
                    heading("Cleanup"),
                    storageActionRow(compact, note: "Keeps all saved items."),
                    storageActionRow(clear, note: "Deletes all saved items."),
                ]),
                storageStatus,
            ], key: "storage", spacing: 12)
    }

    @objc func applyHistoryLimit() {
        guard !storageBusy else { return }
        let input = historyLimitField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let limit = Int(input), (0...1_000_000).contains(limit) else {
            setStorageBusy(
                false, error: "Enter a whole number from 0 to 1,000,000. Use 0 for Unlimited.")
            return
        }
        storageStatus.stringValue = ""
        storageStatus.isHidden = true
        onApplyHistoryLimit?(limit)
    }

    @objc func refreshStorage() {
        onRefreshStorage?()
    }

    @objc func revealStorage() {
        onRevealStorage?()
    }

    @objc func compactStorage() {
        onCompactStorage?()
    }

    @objc func clearStorage() {
        onClearStorage?()
    }

    func refreshStorageLimit() {
        if displayedHistoryLimit != settings.historyLimit {
            historyLimitField.stringValue = String(settings.historyLimit)
            displayedHistoryLimit = settings.historyLimit
        }
    }

    private func storageValue(_ key: String) -> NSTextField {
        let field = label("Loading…")
        field.identifier = NSUserInterfaceItemIdentifier(key)
        field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        storageValues[key] = field
        return field
    }
    private func storageButton(_ title: String, key: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.identifier = NSUserInterfaceItemIdentifier(key)
        button.setContentHuggingPriority(.required, for: .horizontal)
        storageControls.append(button)
        return button
    }
    private func storageMetric(_ title: String, key: String) -> NSView {
        let field = storageValue(key)
        field.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
        field.maximumNumberOfLines = 1
        return group([label(title, secondary: true), field], spacing: 4)
    }
    private func storageDetail(_ title: String, key: String) -> NSView {
        let field = storageValue(key)
        field.alignment = .right
        field.setContentHuggingPriority(.required, for: .horizontal)
        field.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = NSStackView(views: [label(title), field])
        line.distribution = .fill
        line.alignment = .firstBaseline
        line.spacing = 16
        return line
    }
    private func storageActionRow(_ button: NSButton, note: String) -> NSView {
        button.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let line = NSStackView(views: [button, label(note, secondary: true)])
        line.alignment = .centerY
        line.spacing = 12
        return line
    }
}
