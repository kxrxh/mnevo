import AppKit

extension SettingsWindowController {
    // MARK: - Tab selection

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

    // MARK: - Usage and operation state

    func updateStorageUsage(_ usage: StorageUsage) {
        func bytes(_ value: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
        }
        let count = NumberFormatter.localizedString(
            from: NSNumber(value: usage.count), number: .decimal)
        storageValues["storageCount"]?.stringValue = count + (usage.count == 1 ? " item" : " items")

        storageValues["unpinnedBytes"]?.stringValue = bytes(usage.unpinnedBytes)
        storageValues["storageDiskBytes"]?.stringValue = bytes(usage.diskBytes) + " on disk"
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
            displayedHistoryLimit = nil
            refreshStorageLimit()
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

    // MARK: - Page construction

    func storagePage() -> NSViewController {
        for limit in [ageLimit, itemLimit, sizeLimit] {
            storageControls.append(contentsOf: [limit.popup, limit.field])
        }
        let apply = storageButton(
            "Apply Limits", key: "applyHistoryLimit", action: #selector(applyHistoryLimit))
        sizeLimit.popup.toolTip =
            "Counts unpinned clips, thumbnails and previews. Disk space also includes pinned items, search data and reusable space."
        let footer = NSStackView(views: [
            label("Pinned items are always kept.", secondary: true), NSView(), apply,
        ])
        footer.distribution = .fill
        let details = NSButton(
            title: "", target: self, action: #selector(toggleStorageDetails(_:)))
        details.bezelStyle = .disclosure
        details.toolTip = "Show storage details"
        details.setButtonType(.pushOnPushOff)
        details.setAccessibilityLabel("Storage details")
        details.identifier = NSUserInterfaceItemIdentifier("storageDetails")
        let usage = NSStackView(views: [
            details, heading("Storage"), NSView(), storageValue("storageCount"),
            label("·", secondary: true), storageValue("storageDiskBytes"),
        ])
        usage.distribution = .fill
        usage.alignment = .centerY

        let refresh = storageButton(
            "Refresh", key: "refreshStorage", action: #selector(refreshStorage))
        let reveal = storageButton(
            "Show in Finder", key: "revealStorage", action: #selector(revealStorage))
        let actions = NSStackView(views: [refresh, reveal, NSView()])
        storageDetails.orientation = .vertical
        storageDetails.alignment = .leading
        storageDetails.spacing = 6
        for line in [
            storageDetail("Unpinned content", key: "unpinnedBytes"),
            storageDetail("Before compression", key: "storageRawBytes"),
            storageDetail("After compression", key: "storageStoredBytes"),
            storageDetail("Space saved", key: "storageSavings"),
            actions,
        ] {
            storageDetails.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: storageDetails.widthAnchor).isActive = true
        }
        storageDetails.isHidden = true

        let compact = storageButton(
            "Free Up Space", key: "compactStorage", action: #selector(compactStorage))
        let clear = storageButton(
            "Clear History", key: "clearStorage", action: #selector(clearStorage))
        storageStatus.font = .systemFont(ofSize: 12)
        storageStatus.identifier = NSUserInterfaceItemIdentifier("storageStatus")
        storageStatus.isHidden = true

        return page(
            [
                group(
                    [
                        heading("Automatic cleanup"),
                        label(
                            "When you reach a limit, Mnevo removes the oldest items first.",
                            secondary: true),
                    ], spacing: 4),
                group([ageLimit, itemLimit, sizeLimit], spacing: 12),
                footer,
                storageStatus,
                separator(),
                usage,
                storageDetails,
                group(
                    [
                        storageActionRow(
                            compact, note: "Reclaims unused space without deleting items."),
                        storageActionRow(clear, note: "Deletes all unpinned items."),
                    ], spacing: 10),
            ], key: "storage", spacing: 16)
    }

    // MARK: - Actions

    @objc private func toggleStorageDetails(_ sender: NSButton) {
        storageDetails.isHidden = sender.state != .on
        if !storageDetails.isHidden { onRefreshStorage?() }
    }

    @objc func applyHistoryLimit() {
        guard !storageBusy else { return }
        for picker in [ageLimit, itemLimit, sizeLimit] where picker.value == nil {
            setStorageBusy(
                false, error: "Enter a whole number from 1 to 1,000,000 for \(picker.unit).")
            picker.field.selectText(nil)
            return
        }
        guard let items = itemLimit.value, let megabytes = sizeLimit.value,
            let days = ageLimit.value
        else { return }
        storageStatus.stringValue = ""
        storageStatus.isHidden = true
        onApplyHistoryLimits?(HistoryLimits(items: items, megabytes: megabytes, days: days))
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

    // MARK: - Control refresh and layout helpers

    func refreshStorageLimit() {
        let limits = settings.historyLimits
        if displayedHistoryLimit != limits {
            itemLimit.display(limits.items)
            sizeLimit.display(limits.megabytes)
            ageLimit.display(limits.days)
            displayedHistoryLimit = limits
        }
    }

    private func storageValue(_ key: String) -> NSTextField {
        let field = NSTextField(labelWithString: "—")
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

final class HistoryLimitPicker: NSStackView {
    let popup = NSPopUpButton()
    let field = NSTextField()
    let unit: String

    init(title: String, symbol: String, id: String, unit: String, choices: [Int]) {
        self.unit = unit
        super.init(frame: .zero)
        orientation = .horizontal
        distribution = .fill
        alignment = .centerY
        spacing = 10

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        let label = NSTextField(labelWithString: title)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        popup.identifier = NSUserInterfaceItemIdentifier(id + "Picker")
        popup.setAccessibilityLabel(title)
        popup.widthAnchor.constraint(equalToConstant: 146).isActive = true
        popup.addItem(withTitle: unit == "days" ? "Forever" : "No limit")
        popup.lastItem?.tag = 0
        for choice in choices {
            let number = NumberFormatter.localizedString(
                from: NSNumber(value: choice), number: .decimal)
            let option: String
            if unit == "MB" && choice >= 1000 {
                option = "\(choice / 1000) GB"
            } else {
                option = number + " " + (choice == 1 && unit == "days" ? "day" : unit)
            }
            popup.addItem(withTitle: option)
            popup.lastItem?.tag = choice
        }
        popup.menu?.addItem(.separator())
        popup.addItem(withTitle: "Custom (\(unit))")
        popup.lastItem?.tag = -1
        popup.target = self
        popup.action = #selector(changeChoice)
        field.identifier = NSUserInterfaceItemIdentifier(id)
        field.setAccessibilityLabel("Custom limit in " + unit)
        field.widthAnchor.constraint(equalToConstant: 84).isActive = true
        field.alignment = .right
        field.isHidden = true
        for view in [icon, label, field, popup] as [NSView] { addArrangedSubview(view) }
    }

    required init?(coder: NSCoder) { nil }

    var value: Int? {
        guard popup.selectedTag() == -1 else { return popup.selectedTag() }
        guard let number = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
            (1...1_000_000).contains(number)
        else { return nil }
        return number
    }

    func display(_ value: Int) {
        let custom = !popup.selectItem(withTag: value)
        if custom { popup.selectItem(withTag: -1) }
        field.stringValue = value == 0 ? "" : String(value)
        field.isHidden = !custom
    }

    @objc private func changeChoice() {
        field.isHidden = popup.selectedTag() != -1
        if !field.isHidden { field.selectText(nil) }
    }
}
