import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    // MARK: - Coordination callbacks

    var onRecordingChanged: ((Bool) -> Void)?
    var onLaunchAtLoginChange: ((Bool) -> String?)?
    var onOpenLoginItemsSettings: (() -> Void)?
    var onRestartForPaste: (() throws -> Void)?
    var onOpenAccessibility: (() -> Void)?
    var onWindowBecameKey: (() -> Void)?
    var onClose: (() -> Void)?
    var onRefreshStorage: (() -> Void)?
    var onApplyHistoryLimits: ((HistoryLimits) -> Void)?
    var onCompactStorage: (() -> Void)?
    var onClearStorage: (() -> Void)?
    var onRevealStorage: (() -> Void)?
    var onConfirmReset: (() -> Bool)?

    // MARK: - Settings and shared controls

    var settings: AppSettings
    private let onChange: (AppSettings) -> String?
    var recorders: [String: ShortcutRecorder] = [:]
    var shortcutClearButtons: [String: NSButton] = [:]
    var checkboxes: [String: NSButton] = [:]
    var sliders: [String: NSSlider] = [:]
    var sliderLabels: [String: NSTextField] = [:]
    var colorWells: [String: NSColorWell] = [:]
    var errorLabels: [String: NSTextField] = [:]
    var pageErrors: [String: String] = [:]

    // MARK: - Page state

    let openShortcutIssue = NSTextField(wrappingLabelWithString: "")
    var openShortcutIssueRow: NSView?

    let appearancePreview = SettingsAppearancePreview()
    let surfaceNote = NSTextField(wrappingLabelWithString: "")
    let themePopup = NSPopUpButton()
    let surfacePopup = NSPopUpButton()

    var launchAtLoginEnabled = false
    var launchAtLoginCanChange = false
    var launchAtLoginNeedsApproval = false
    var loginStatus: NSTextField?
    var loginItemsButton: NSButton?
    let pasteNote = NSTextField(wrappingLabelWithString: "")
    let restartForPasteButton = NSButton()
    var resetButtons: [NSButton] = []

    var storageControls: [NSControl] = []
    var storageValues: [String: NSTextField] = [:]
    let itemLimit = HistoryLimitPicker(
        title: "Maximum items", symbol: "square.stack", id: "historyLimit", unit: "items",
        choices: [100, 500, 1000, 5000, 10000])
    let sizeLimit = HistoryLimitPicker(
        title: "Maximum size", symbol: "internaldrive", id: "historyMegabytes", unit: "MB",
        choices: [100, 250, 500, 1000, 2000, 5000])
    let ageLimit = HistoryLimitPicker(
        title: "Keep history for", symbol: "clock", id: "historyDays", unit: "days",
        choices: [1, 7, 14, 30, 90, 365])
    let storageDetails = NSStackView()
    let storageStatus = NSTextField(wrappingLabelWithString: "")
    var storageBusy = false
    var displayedHistoryLimit: HistoryLimits?

    private var displayObserver: NSObjectProtocol?

    // MARK: - Window lifecycle

    init(settings: AppSettings, onChange: @escaping (AppSettings) -> String?) {
        self.settings = settings.normalized()
        self.onChange = onChange

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Mnevo Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        window.contentViewController = makeSettingsTabs()
        displayObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        window.center()
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let displayObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(displayObserver)
        }
    }

    private func makeSettingsTabs() -> SettingsTabViewController {
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []

        let general = NSTabViewItem(viewController: generalPage())
        general.label = "General"
        general.identifier = "general"
        general.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "General")

        let storage = NSTabViewItem(viewController: storagePage())
        storage.label = "Storage"
        storage.identifier = "storage"
        storage.image = NSImage(
            systemSymbolName: "internaldrive", accessibilityDescription: "Storage")

        let appearance = NSTabViewItem(viewController: appearancePage())
        appearance.label = "Appearance"
        appearance.identifier = "appearance"
        appearance.image = NSImage(
            systemSymbolName: "paintpalette", accessibilityDescription: "Appearance")

        tabs.addTabViewItem(general)
        tabs.addTabViewItem(storage)
        tabs.addTabViewItem(appearance)
        tabs.onSelection = { [weak self] item in
            if item?.identifier as? String == "storage" {
                self?.onRefreshStorage?()
            }
            self?.refreshPageErrors()
            if item?.identifier as? String == "appearance" {
                self?.refreshAppearancePreview()
            }
        }
        return tabs
    }

    // MARK: - External updates

    func update(_ settings: AppSettings) {
        self.settings = settings.normalized()
        refresh()
    }

    func updateOpenShortcutIssue(_ error: String?) {
        openShortcutIssue.stringValue = error ?? ""
        openShortcutIssue.toolTip = error
        refreshPageErrors()
    }

    // MARK: - Window events

    func windowWillClose(_ notification: Notification) {
        for recorder in recorders.values { recorder.stopRecording() }
        // Deactivating an unused well can initialize the shared color picker.
        for well in colorWells.values where well.isActive { well.deactivate() }
        onClose?()
    }

    func windowDidResignKey(_ notification: Notification) {
        for recorder in recorders.values { recorder.stopRecording() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        onWindowBecameKey?()
    }

    // MARK: - Page selection and validation

    var selectedPageKey: String {
        guard let tabs = window?.contentViewController as? NSTabViewController,
            tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex)
        else {
            return "general"
        }
        return tabs.tabViewItems[tabs.selectedTabViewItemIndex].identifier as? String ?? "general"
    }

    func showPageError(_ message: String?, on page: String? = nil) {
        pageErrors[page ?? selectedPageKey] = message
        refreshPageErrors()
    }

    func refreshPageErrors() {
        for (key, field) in errorLabels {
            field.stringValue = pageErrors[key] ?? ""
            field.toolTip = pageErrors[key]
            field.isHidden = key != selectedPageKey || field.stringValue.isEmpty
        }
        let hideShortcutIssue =
            openShortcutIssue.stringValue.isEmpty || pageErrors["general"] != nil
        openShortcutIssue.isHidden = hideShortcutIssue
        openShortcutIssueRow?.isHidden = hideShortcutIssue
    }

    @discardableResult
    func apply(_ candidate: AppSettings) -> Bool {
        let normalized = candidate.normalized()
        if let error = normalized.validationError() ?? onChange(normalized) {
            showPageError(error)
            refresh()
            return false
        }

        settings = normalized
        showPageError(nil)
        refresh()
        return true
    }

    // MARK: - Control actions

    @objc func toggle(_ sender: NSButton) {
        if sender.identifier?.rawValue == "launchAtLogin" {
            // Use the supplied system state instead of the checkbox's mixed-state cycle.
            let enabled = !(launchAtLoginEnabled || launchAtLoginNeedsApproval)
            if let error = onLaunchAtLoginChange?(enabled) {
                showPageError(error, on: "general")
            } else {
                showPageError(nil, on: "general")
            }
            refresh()
            return
        }
        var candidate = settings

        switch sender.identifier?.rawValue {
        case "hoverPreview": candidate.hoverPreview = sender.state == .on
        case "useCustomBackground": candidate.useCustomBackground = sender.state == .on
        case "showThumbnails": candidate.showThumbnails = sender.state == .on
        case "showMenuBarIcon": candidate.showMenuBarIcon = sender.state == .on
        case "openHistoryOnLaunch": candidate.openHistoryOnLaunch = sender.state == .on
        case "pasteOnSelect": candidate.pasteOnSelect = sender.state == .on
        default: return
        }
        apply(candidate)
    }

    @objc func slide(_ sender: NSSlider) {
        var candidate = settings

        switch sender.identifier?.rawValue {
        case "hoverDelay": candidate.hoverDelay = sender.doubleValue
        case "opacity": candidate.opacity = sender.doubleValue
        case "cornerRadius": candidate.cornerRadius = sender.doubleValue
        case "popupWidth": candidate.popupWidth = sender.doubleValue
        case "fontSize": candidate.fontSize = sender.doubleValue
        default: return
        }
        apply(candidate)
    }

    @objc func resetDefaults() {
        guard !storageBusy else { return }

        for recorder in recorders.values { recorder.stopRecording() }
        guard onConfirmReset?() ?? confirmReset() else { return }

        displayedHistoryLimit = nil
        if apply(AppSettings()) {
            pageErrors.removeAll()
            refreshPageErrors()
        }
    }

    func confirmReset() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Reset all settings?"
        alert.informativeText = """
            Shortcuts, automatic paste, appearance, startup and history limits will return to defaults.

            Saved history and Launch at login are unchanged.
            """
        alert.addButton(withTitle: "Reset Settings")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: - Control refresh

    func refresh() {
        refreshStorageLimit()
        refreshGeneralControls()
        refreshAppearanceControls()
        refreshPageErrors()
        if selectedPageKey == "appearance" {
            refreshAppearancePreview()
        }
    }
}
