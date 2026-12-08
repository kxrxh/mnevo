import AppKit

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private final class SettingsTabViewController: NSTabViewController {
    var onSelection: ((NSTabViewItem?) -> Void)?
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        onSelection?(tabViewItem)
    }
}

private final class SettingsAppearancePreview: NSView {
    let surface = AppearanceSurface()
    private let search = NSTextField(labelWithString: "Search…")
    private let icon = NSImageView()
    private let selection = NSView()
    private let title = NSTextField(labelWithString: "A saved clipboard item")
    private let shortcut = NSTextField(labelWithString: "⌘ 1")
    private let other = NSTextField(labelWithString: "Text, images and files")

    init() {
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier("appearancePreview")
        setAccessibilityLabel("Appearance preview with sample clipboard items")
        toolTip = "Sample content. Appearance changes apply immediately."
        surface.identifier = NSUserInterfaceItemIdentifier("appearancePreviewSurface")
        surface.frame = bounds
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        let header = NSStackView(views: [icon, search])
        header.spacing = 6
        icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 14).isActive = true
        selection.wantsLayer = true
        selection.layer?.cornerRadius = 7
        title.identifier = NSUserInterfaceItemIdentifier("appearancePreviewTitle")
        other.identifier = NSUserInterfaceItemIdentifier("appearancePreviewBody")
        for field in [title, shortcut] {
            field.translatesAutoresizingMaskIntoConstraints = false
            selection.addSubview(field)
        }
        title.lineBreakMode = .byTruncatingTail
        shortcut.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            selection.heightAnchor.constraint(equalToConstant: 30),
            title.leadingAnchor.constraint(equalTo: selection.leadingAnchor, constant: 10),
            title.trailingAnchor.constraint(lessThanOrEqualTo: shortcut.leadingAnchor, constant: -12),
            title.centerYAnchor.constraint(equalTo: selection.centerYAnchor),
            shortcut.trailingAnchor.constraint(equalTo: selection.trailingAnchor, constant: -10),
            shortcut.centerYAnchor.constraint(equalTo: selection.centerYAnchor)
        ])
        let stack = NSStackView(views: [header, selection, other])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: surface.content.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: surface.content.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: surface.content.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: surface.content.bottomAnchor, constant: -8)
        ])
        for view in [header, selection, other] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        heightAnchor.constraint(equalToConstant: 112).isActive = true
    }
    required init?(coder: NSCoder) { nil }
    func apply(_ settings: AppSettings) {
        surface.apply(settings)
        surface.layer?.borderWidth = 1
        surface.effectiveAppearance.performAsCurrentDrawingAppearance { surface.layer?.borderColor = NSColor.separatorColor.cgColor }
        search.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        search.textColor = settings.secondaryTextColor
        icon.contentTintColor = settings.secondaryTextColor
        other.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        other.textColor = settings.bodyColor
        selection.layer?.backgroundColor = settings.accentColor.cgColor
        title.font = .systemFont(ofSize: CGFloat(settings.fontSize))
        shortcut.font = .systemFont(ofSize: CGFloat(settings.fontSize - 1), weight: .medium)
        title.textColor = settings.accentColor.mnevoContrastingText
        shortcut.textColor = settings.accentColor.mnevoContrastingText
    }
}

private final class ShortcutRecorder: NSButton {
    var shortcut: KeyboardShortcut? { didSet { refreshTitle() } }
    var onShortcut: ((KeyboardShortcut) -> Void)?
    var onRecording: ((Bool) -> Void)?
    private(set) var recording = false
    override var acceptsFirstResponder: Bool { true }

    init(shortcut: KeyboardShortcut?, name: String) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = .systemFont(ofSize: 13, weight: .medium)
        target = self
        action = #selector(beginRecording)
        identifier = NSUserInterfaceItemIdentifier("shortcutRecorder.\(name)")
        setAccessibilityLabel("\(name) shortcut")
        toolTip = "Click, then press a shortcut. Escape cancels."
        refreshTitle()
    }
    required init?(coder: NSCoder) { nil }
    @objc private func beginRecording() {
        guard !recording else { return }
        window?.makeFirstResponder(self)
        recording = true
        onRecording?(true)
        refreshTitle()
    }
    func stopRecording() {
        guard recording else { return }
        recording = false
        refreshTitle()
        onRecording?(false)
    }
    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }
    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        if event.keyCode == 53 { stopRecording(); return }
        if event.keyCode == 48 {
            stopRecording()
            if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) }
            else { window?.selectNextKeyView(self) }
            return
        }
        let captured = KeyboardShortcut(keyCode: event.keyCode, modifiers: event.modifierFlags.intersection(KeyboardShortcut.modifierMask).rawValue)
        // Apply while recording is suspended; the app restores global registration after the callback.
        onShortcut?(captured)
        stopRecording()
    }
    private func refreshTitle() {
        title = recording ? "Type shortcut…" : (shortcut?.displayName ?? "Record shortcut…")
        setAccessibilityValue(title)
    }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onRecordingChanged: ((Bool) -> Void)?
    var onLaunchAtLoginChange: ((Bool) -> String?)?
    var onOpenLoginItemsSettings: (() -> Void)?
    var onWindowBecameKey: (() -> Void)?
    var onClose: (() -> Void)?
    var onRefreshStorage: (() -> Void)?
    var onApplyHistoryLimit: ((Int) -> Void)?
    var onCompactStorage: (() -> Void)?
    var onClearStorage: (() -> Void)?
    var onRevealStorage: (() -> Void)?
    var onConfirmReset: (() -> Bool)?
    private var settings: AppSettings
    private let onChange: (AppSettings) -> String?
    private var recorders: [String: ShortcutRecorder] = [:]
    private var shortcutClearButtons: [String: NSButton] = [:]
    private var checkboxes: [String: NSButton] = [:]
    private var sliders: [String: NSSlider] = [:]
    private var sliderLabels: [String: NSTextField] = [:]
    private var colorWells: [String: NSColorWell] = [:]
    private var errorLabels: [String: NSTextField] = [:]
    private var pageErrors: [String: String] = [:]
    private let openShortcutIssue = NSTextField(wrappingLabelWithString: "")
    private var openShortcutIssueRow: NSView?
    private let appearancePreview = SettingsAppearancePreview()
    private let surfaceNote = NSTextField(wrappingLabelWithString: "")
    private let themePopup = NSPopUpButton()
    private let surfacePopup = NSPopUpButton()
    private var launchAtLoginEnabled = false
    private var launchAtLoginCanChange = false
    private var launchAtLoginNeedsApproval = false
    private var loginStatus: NSTextField?
    private var loginItemsButton: NSButton?
    private var resetButtons: [NSButton] = []
    private var storageControls: [NSControl] = []
    private var storageValues: [String: NSTextField] = [:]
    private let historyLimitField = NSTextField()
    private let storageStatus = NSTextField(wrappingLabelWithString: "")
    private var storageBusy = false
    private var displayedHistoryLimit: Int?
    private var displayObserver: NSObjectProtocol?

    init(settings: AppSettings, onChange: @escaping (AppSettings) -> String?) {
        self.settings = settings.normalized()
        self.onChange = onChange
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Mnevo Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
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
        storage.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: "Storage")
        let appearance = NSTabViewItem(viewController: appearancePage())
        appearance.label = "Appearance"
        appearance.identifier = "appearance"
        appearance.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "Appearance")
        tabs.addTabViewItem(general)
        tabs.addTabViewItem(storage)
        tabs.addTabViewItem(appearance)
        tabs.onSelection = { [weak self] item in
            if item?.identifier as? String == "storage" { self?.onRefreshStorage?() }
            self?.refreshPageErrors()
            if item?.identifier as? String == "appearance" { self?.refreshAppearancePreview() }
        }
        window.contentViewController = tabs
        displayObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        window.center()
        refresh()
    }
    required init?(coder: NSCoder) { nil }
    deinit {
        if let displayObserver { NSWorkspace.shared.notificationCenter.removeObserver(displayObserver) }
    }
    func update(_ settings: AppSettings) {
        self.settings = settings.normalized()
        refresh()
    }
    func updateOpenShortcutIssue(_ error: String?) {
        openShortcutIssue.stringValue = error ?? ""
        openShortcutIssue.toolTip = error
        refreshPageErrors()
    }
    var isStorageTabSelected: Bool {
        guard let tabs = window?.contentViewController as? NSTabViewController,
              tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex) else { return false }
        return tabs.tabViewItems[tabs.selectedTabViewItemIndex].identifier as? String == "storage"
    }
    func selectStorageTab() {
        guard let tabs = window?.contentViewController as? NSTabViewController,
              let index = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == "storage" }) else { return }
        if tabs.selectedTabViewItemIndex == index { onRefreshStorage?() }
        else { tabs.selectedTabViewItemIndex = index }
    }
    func updateStorageUsage(_ usage: StorageUsage) {
        func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
        storageValues["storageCount"]?.stringValue = NumberFormatter.localizedString(from: NSNumber(value: usage.count), number: .decimal)
        storageValues["storageDiskBytes"]?.stringValue = bytes(usage.diskBytes)
        storageValues["storageRawBytes"]?.stringValue = bytes(usage.rawBytes)
        storageValues["storageStoredBytes"]?.stringValue = bytes(usage.storedBytes)
        let saved = max(0, usage.rawBytes - usage.storedBytes)
        storageValues["storageSavings"]?.stringValue = usage.rawBytes > 0
            ? "\(Int((Double(saved) / Double(usage.rawBytes) * 100).rounded()))% · \(bytes(saved))" : "—"
    }
    func setStorageBusy(_ busy: Bool, message: String = "", error: String? = nil) {
        if storageBusy && !busy {
            historyLimitField.stringValue = String(settings.historyLimit)
            displayedHistoryLimit = settings.historyLimit
        }
        storageBusy = busy
        storageControls.forEach { $0.isEnabled = !busy }
        resetButtons.forEach { $0.isEnabled = !busy }
        storageStatus.stringValue = error ?? message
        storageStatus.textColor = error == nil ? .secondaryLabelColor : .systemRed
        storageStatus.isHidden = storageStatus.stringValue.isEmpty
        if error != nil && isStorageTabSelected {
            window?.contentView?.layoutSubtreeIfNeeded()
            storageStatus.scrollToVisible(storageStatus.bounds)
        }
    }
    func updateLaunchAtLogin(enabled: Bool, note: String, canChange: Bool = true, needsApproval: Bool = false) {
        launchAtLoginEnabled = enabled
        launchAtLoginCanChange = canChange
        launchAtLoginNeedsApproval = needsApproval
        loginStatus?.stringValue = note
        loginStatus?.isHidden = note.isEmpty
        refresh()
    }
    func windowWillClose(_ notification: Notification) {
        recorders.values.forEach { $0.stopRecording() }
        colorWells.values.forEach { $0.deactivate() }
        onClose?()
    }
    func windowDidResignKey(_ notification: Notification) { recorders.values.forEach { $0.stopRecording() } }
    func windowDidBecomeKey(_ notification: Notification) { onWindowBecameKey?() }

    private func label(_ title: String, secondary: Bool = false) -> NSTextField {
        let view = NSTextField(wrappingLabelWithString: title)
        view.font = .systemFont(ofSize: secondary ? 12 : 13)
        view.textColor = secondary ? .secondaryLabelColor : .labelColor
        return view
    }
    private func heading(_ title: String) -> NSTextField {
        let view = label(title)
        view.font = .systemFont(ofSize: 13, weight: .semibold)
        return view
    }
    private func row(_ title: String, _ control: NSView) -> NSView {
        let name = label(title)
        name.alignment = .right
        name.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let stack = NSStackView(views: [name, control])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 16
        control.widthAnchor.constraint(equalToConstant: 330).isActive = true
        return stack
    }
    private func separator() -> NSView {
        let view = NSBox()
        view.boxType = .separator
        return view
    }
    private var selectedPageKey: String {
        guard let tabs = window?.contentViewController as? NSTabViewController,
              tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex) else { return "general" }
        return tabs.tabViewItems[tabs.selectedTabViewItemIndex].identifier as? String ?? "general"
    }
    private func showPageError(_ message: String?, on page: String? = nil) {
        pageErrors[page ?? selectedPageKey] = message
        refreshPageErrors()
    }
    private func refreshPageErrors() {
        for (key, field) in errorLabels {
            field.stringValue = pageErrors[key] ?? ""
            field.toolTip = pageErrors[key]
            field.isHidden = key != selectedPageKey || field.stringValue.isEmpty
        }
        let hideShortcutIssue = openShortcutIssue.stringValue.isEmpty || pageErrors["general"] != nil
        openShortcutIssue.isHidden = hideShortcutIssue
        openShortcutIssueRow?.isHidden = hideShortcutIssue
    }
    private func group(_ content: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: content)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        for view in content { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }
    private func page(_ content: [NSView], key: String, spacing: CGFloat = 15) -> NSViewController {
        let controller = NSViewController()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 600))
        controller.view = root
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let document = SettingsDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        let stack = NSStackView(views: content)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let reset = NSButton(title: "Reset All Settings…", target: self, action: #selector(resetDefaults))
        reset.bezelStyle = .rounded
        reset.identifier = NSUserInterfaceItemIdentifier("resetAllSettings")
        reset.toolTip = "Restore all Mnevo preferences. Saved history and Launch at login are kept."
        reset.setContentHuggingPriority(.required, for: .horizontal)
        resetButtons.append(reset)
        let error = label("", secondary: true)
        error.textColor = .systemRed
        error.maximumNumberOfLines = 2
        error.setContentHuggingPriority(.defaultLow, for: .horizontal)
        error.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        error.isHidden = true
        error.identifier = NSUserInterfaceItemIdentifier("settingsError")
        errorLabels[key] = error
        for view in [scroll, reset, error] { view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view) }
        let preferredDocumentHeight = document.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        preferredDocumentHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            preferredDocumentHeight,
            document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: reset.topAnchor, constant: -18),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -26),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -24),
            reset.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 26),
            reset.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            error.leadingAnchor.constraint(equalTo: reset.trailingAnchor, constant: 16),
            error.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -26),
            error.centerYAnchor.constraint(equalTo: reset.centerYAnchor),
        ])
        for item in content { item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return controller
    }
    private func shortcutRow(_ title: String, key: String, value: KeyboardShortcut?) -> NSView {
        let recorder = ShortcutRecorder(shortcut: value, name: title)
        recorder.onShortcut = { [weak self] shortcut in self?.changeShortcut(key, to: shortcut) }
        recorder.onRecording = { [weak self] active in self?.onRecordingChanged?(active) }
        if key == "open" { recorder.toolTip = "Open history, choose an item to copy, then paste with ⌘V. Click to change this shortcut." }
        else if key == "preview" { recorder.toolTip = "Select a history row, then use this shortcut to preview. Click to change it." }
        else { recorder.toolTip = "Delete the selected history item. Click to change this shortcut." }
        recorders[key] = recorder
        let clear = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear \(title) shortcut") ?? NSImage(), target: self, action: #selector(clearShortcut(_:)))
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
    private func checkbox(_ title: String, key: String) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: #selector(toggle(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(key)
        button.setAccessibilityLabel(title)
        checkboxes[key] = button
        return button
    }
    private func slider(_ key: String, minimum: Double, maximum: Double, step: Double, title: String) -> NSView {
        let slider = NSSlider(value: minimum, minValue: minimum, maxValue: maximum, target: self, action: #selector(slide(_:)))
        slider.identifier = NSUserInterfaceItemIdentifier(key)
        slider.setAccessibilityLabel(title)
        slider.isContinuous = false
        slider.numberOfTickMarks = Int(((maximum - minimum) / step).rounded()) + 1
        slider.allowsTickMarkValuesOnly = true
        sliders[key] = slider
        let value = label("", secondary: true)
        value.alignment = .right
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.widthAnchor.constraint(equalToConstant: 64).isActive = true
        sliderLabels[key] = value
        let group = NSStackView(views: [slider, value])
        group.spacing = 12
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row(title + ":", group)
    }
    private func generalPage() -> NSViewController {
        let login = checkbox("Launch at login", key: "launchAtLogin")
        login.allowsMixedState = true
        let status = label("", secondary: true)
        status.identifier = NSUserInterfaceItemIdentifier("loginItemStatus")
        status.maximumNumberOfLines = 2
        status.isHidden = true
        loginStatus = status
        let loginItems = NSButton(title: "Open Login Items Settings…", target: self, action: #selector(openLoginItemsSettings))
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
        return page([
            group([
                heading("Startup"),
                icon,
                checkbox("Open history at startup", key: "openHistoryOnLaunch"),
                login,
                status,
                loginItemsGroup,
                label("Icon hidden? Reopen Mnevo from Finder for Settings.", secondary: true)
            ]),
            separator(),
            group([
                heading("Shortcuts"),
                label("Click a shortcut, then press new keys. Escape cancels.", secondary: true),
                shortcutRow("Open history", key: "open", value: settings.openShortcut),
                issueRow,
                shortcutRow("Preview", key: "preview", value: settings.previewShortcut),
                shortcutRow("Delete", key: "delete", value: settings.deleteShortcut)
            ]),
            separator(),
            group([
                heading("Hover preview"),
                hover,
                slider("hoverDelay", minimum: 1, maximum: 5, step: 0.5, title: "Delay"),
                label("Moving the pointer restarts the delay.", secondary: true)
            ])
        ], key: "general", spacing: 12)
    }
    private func appearancePage() -> NSViewController {
        themePopup.addItems(withTitles: ["System", "Light", "Dark"])
        themePopup.identifier = NSUserInterfaceItemIdentifier("theme")
        themePopup.target = self; themePopup.action = #selector(pickTheme(_:))
        surfacePopup.addItems(withTitles: ["Solid", "Frosted", "Liquid Glass"])
        surfacePopup.identifier = NSUserInterfaceItemIdentifier("surface")
        surfacePopup.target = self; surfacePopup.action = #selector(pickSurface(_:))
        surfacePopup.toolTip = "Liquid Glass uses macOS 26 or later; earlier versions use Frosted. Reduce Transparency uses Solid."
        let custom = checkbox("Custom color", key: "useCustomBackground")
        custom.toolTip = "Use a custom background for Solid or a tint for Frosted and Liquid Glass."
        let background = NSColorWell()
        background.identifier = NSUserInterfaceItemIdentifier("backgroundHex")
        background.target = self; background.action = #selector(pickColor(_:))
        background.setAccessibilityLabel("Background color")
        background.widthAnchor.constraint(equalToConstant: 48).isActive = true
        colorWells["backgroundHex"] = background
        let backgroundGroup = NSStackView(views: [custom, NSView(), background])
        backgroundGroup.spacing = 8
        let accent = NSColorWell()
        accent.identifier = NSUserInterfaceItemIdentifier("accentHex")
        accent.target = self; accent.action = #selector(pickColor(_:))
        accent.setAccessibilityLabel("Selection color")
        colorWells["accentHex"] = accent
        let accentGroup = NSStackView(views: [accent, NSView()])
        accent.widthAnchor.constraint(equalToConstant: 48).isActive = true
        surfaceNote.identifier = NSUserInterfaceItemIdentifier("surfaceNote")
        surfaceNote.font = .systemFont(ofSize: 12)
        surfaceNote.textColor = .secondaryLabelColor
        surfaceNote.isHidden = true
        return page([
            group([heading("Preview"), appearancePreview]),
            separator(),
            group([
                heading("Theme and surface"),
                row("Theme:", themePopup),
                row("Surface:", surfacePopup),
                surfaceNote
            ]),
            separator(),
            group([
                heading("Colors"),
                row("Background:", backgroundGroup),
                row("Selection:", accentGroup),
                slider("opacity", minimum: 0.65, maximum: 1, step: 0.05, title: "Opacity")
            ]),
            separator(),
            group([
                heading("Layout"),
                slider("cornerRadius", minimum: 0, maximum: 24, step: 1, title: "Corner radius"),
                slider("popupWidth", minimum: 420, maximum: 720, step: 20, title: "Popup width"),
                slider("fontSize", minimum: 12, maximum: 18, step: 1, title: "Text size"),
                checkbox("Show image thumbnails", key: "showThumbnails")
            ])
        ], key: "appearance", spacing: 12)
    }
    private func refreshAppearancePreview() {
        appearancePreview.apply(settings)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            surfaceNote.stringValue = "Reduce Transparency is on. Using a solid surface."
        } else if settings.surface == .liquidGlass {
            if #available(macOS 26, *) { surfaceNote.stringValue = "" }
            else { surfaceNote.stringValue = "Liquid Glass uses Frosted on this macOS version." }
        } else {
            surfaceNote.stringValue = ""
        }
        surfaceNote.isHidden = surfaceNote.stringValue.isEmpty
    }
    private func storagePage() -> NSViewController {
        func value(_ key: String) -> NSTextField {
            let field = label("Loading…")
            field.identifier = NSUserInterfaceItemIdentifier(key)
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            storageValues[key] = field
            return field
        }
        func button(_ title: String, key: String, action: Selector) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.identifier = NSUserInterfaceItemIdentifier(key)
            button.setContentHuggingPriority(.required, for: .horizontal)
            storageControls.append(button)
            return button
        }
        func metric(_ title: String, key: String) -> NSView {
            let field = value(key)
            field.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
            field.maximumNumberOfLines = 1
            return group([label(title, secondary: true), field], spacing: 4)
        }
        func detail(_ title: String, key: String) -> NSView {
            let field = value(key)
            field.alignment = .right
            field.setContentHuggingPriority(.required, for: .horizontal)
            field.setContentCompressionResistancePriority(.required, for: .horizontal)
            let line = NSStackView(views: [label(title), field])
            line.distribution = .fill
            line.alignment = .firstBaseline
            line.spacing = 16
            return line
        }
        func action(_ button: NSButton, note: String) -> NSView {
            button.widthAnchor.constraint(equalToConstant: 132).isActive = true
            let line = NSStackView(views: [button, label(note, secondary: true)])
            line.alignment = .centerY
            line.spacing = 12
            return line
        }
        let disk = metric("Disk space", key: "storageDiskBytes")
        disk.toolTip = "Total space used by history, previews and search data."
        let metrics = NSStackView(views: [disk, metric("Saved items", key: "storageCount")])
        metrics.distribution = .fillEqually
        metrics.spacing = 24
        historyLimitField.identifier = NSUserInterfaceItemIdentifier("historyLimit")
        historyLimitField.setAccessibilityLabel("Maximum history items")
        historyLimitField.placeholderString = "0 for Unlimited"
        historyLimitField.font = .systemFont(ofSize: 13)
        historyLimitField.widthAnchor.constraint(equalToConstant: 96).isActive = true
        storageControls.append(historyLimitField)
        let apply = button("Apply", key: "applyHistoryLimit", action: #selector(applyHistoryLimit))
        let limit = NSStackView(views: [label("Maximum items"), NSView(), historyLimitField, apply])
        limit.alignment = .centerY
        limit.spacing = 12
        let refresh = button("Refresh", key: "refreshStorage", action: #selector(refreshStorage))
        let reveal = button("Show in Finder", key: "revealStorage", action: #selector(revealStorage))
        let usageActions = NSStackView(views: [refresh, reveal, NSView()])
        usageActions.spacing = 8
        let compact = button("Free Up Space", key: "compactStorage", action: #selector(compactStorage))
        let clear = button("Clear History…", key: "clearStorage", action: #selector(clearStorage))
        storageStatus.font = .systemFont(ofSize: 12)
        storageStatus.identifier = NSUserInterfaceItemIdentifier("storageStatus")
        storageStatus.isHidden = true
        return page([
            group([metrics, usageActions]),
            separator(),
            group([
                heading("Compression"),
                detail("Before compression", key: "storageRawBytes"),
                detail("After compression", key: "storageStoredBytes"),
                detail("Saved", key: "storageSavings")
            ], spacing: 6),
            separator(),
            group([
                heading("History limit"),
                limit,
                label("0 = unlimited. Oldest items are removed first.", secondary: true)
            ]),
            separator(),
            group([
                heading("Cleanup"),
                action(compact, note: "Keeps all saved items."),
                action(clear, note: "Deletes all saved items.")
            ]),
            storageStatus
        ], key: "storage", spacing: 12)
    }
    @objc private func applyHistoryLimit() {
        guard !storageBusy else { return }
        guard let limit = Int(historyLimitField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)), (0...1_000_000).contains(limit) else {
            setStorageBusy(false, error: "Enter a whole number from 0 to 1,000,000. Use 0 for Unlimited.")
            return
        }
        storageStatus.stringValue = ""
        storageStatus.isHidden = true
        onApplyHistoryLimit?(limit)
    }
    @objc private func refreshStorage() { onRefreshStorage?() }
    @objc private func revealStorage() { onRevealStorage?() }
    @objc private func compactStorage() { onCompactStorage?() }
    @objc private func clearStorage() { onClearStorage?() }
    @discardableResult private func apply(_ candidate: AppSettings) -> Bool {
        let normalized = candidate.normalized()
        if let error = normalized.validationError() ?? onChange(normalized) {
            showPageError(error)
            refresh()
            return false
        } else {
            settings = normalized
            showPageError(nil)
        }
        refresh()
        return true
    }
    private func refresh() {
        if displayedHistoryLimit != settings.historyLimit {
            historyLimitField.stringValue = String(settings.historyLimit)
            displayedHistoryLimit = settings.historyLimit
        }
        recorders["open"]?.shortcut = settings.openShortcut
        recorders["preview"]?.shortcut = settings.previewShortcut
        recorders["delete"]?.shortcut = settings.deleteShortcut
        for (key, value) in [("open", settings.openShortcut), ("preview", settings.previewShortcut), ("delete", settings.deleteShortcut)] {
            shortcutClearButtons[key]?.isEnabled = value != nil
        }
        checkboxes["hoverPreview"]?.state = settings.hoverPreview ? .on : .off
        checkboxes["useCustomBackground"]?.state = settings.useCustomBackground ? .on : .off
        checkboxes["showThumbnails"]?.state = settings.showThumbnails ? .on : .off
        checkboxes["showMenuBarIcon"]?.state = settings.showMenuBarIcon ? .on : .off
        checkboxes["openHistoryOnLaunch"]?.state = settings.openHistoryOnLaunch ? .on : .off
        checkboxes["launchAtLogin"]?.state = launchAtLoginNeedsApproval ? .mixed : (launchAtLoginEnabled ? .on : .off)
        checkboxes["launchAtLogin"]?.isEnabled = launchAtLoginCanChange
        loginStatus?.isHidden = (loginStatus?.stringValue.isEmpty ?? true) || (launchAtLoginCanChange && !launchAtLoginNeedsApproval)
        checkboxes["launchAtLogin"]?.toolTip = loginStatus?.stringValue
        loginItemsButton?.isEnabled = launchAtLoginCanChange && onOpenLoginItemsSettings != nil
        loginItemsButton?.superview?.isHidden = !launchAtLoginNeedsApproval
        themePopup.selectItem(at: AppTheme.allCases.firstIndex(of: settings.theme) ?? 0)
        surfacePopup.selectItem(at: SurfaceStyle.allCases.firstIndex(of: settings.surface) ?? 0)
        for (key, value) in [("opacity", settings.opacity), ("cornerRadius", settings.cornerRadius), ("popupWidth", settings.popupWidth), ("fontSize", settings.fontSize), ("hoverDelay", settings.hoverDelay)] { sliders[key]?.doubleValue = value }
        sliderLabels["opacity"]?.stringValue = "\(Int((settings.opacity * 100).rounded()))%"
        sliderLabels["cornerRadius"]?.stringValue = "\(Int(settings.cornerRadius)) pt"
        sliderLabels["popupWidth"]?.stringValue = "\(Int(settings.popupWidth)) pt"
        sliderLabels["fontSize"]?.stringValue = "\(Int(settings.fontSize)) pt"
        sliderLabels["hoverDelay"]?.stringValue = String(format: "%.1f s", settings.hoverDelay)
        sliders["hoverDelay"]?.isEnabled = settings.hoverPreview
        colorWells["backgroundHex"]?.isEnabled = settings.useCustomBackground
        colorWells["backgroundHex"]?.color = settingsColor(settings.backgroundHex)
        colorWells["accentHex"]?.color = settingsColor(settings.accentHex)
        switch settings.theme {
        case .system: window?.appearance = nil
        case .light: window?.appearance = NSAppearance(named: .aqua)
        case .dark: window?.appearance = NSAppearance(named: .darkAqua)
        }
        refreshPageErrors()
        if selectedPageKey == "appearance" { refreshAppearancePreview() }
    }
    private func changeShortcut(_ key: String, to value: KeyboardShortcut?) {
        var candidate = settings
        switch key {
        case "open": candidate.openShortcut = value
        case "preview": candidate.previewShortcut = value
        case "delete": candidate.deleteShortcut = value
        default: return
        }
        apply(candidate)
    }
    @objc private func clearShortcut(_ sender: NSButton) { changeShortcut(sender.identifier?.rawValue ?? "", to: nil) }
    @objc private func toggle(_ sender: NSButton) {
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
        default: return
        }
        apply(candidate)
    }
    @objc private func openLoginItemsSettings() { onOpenLoginItemsSettings?() }
    @objc private func slide(_ sender: NSSlider) {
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
    @objc private func pickTheme(_ sender: NSPopUpButton) {
        var candidate = settings
        candidate.theme = AppTheme.allCases[sender.indexOfSelectedItem]
        apply(candidate)
    }
    @objc private func pickSurface(_ sender: NSPopUpButton) {
        var candidate = settings
        candidate.surface = SurfaceStyle.allCases[sender.indexOfSelectedItem]
        apply(candidate)
    }
    @objc private func pickColor(_ sender: NSColorWell) {
        guard let rgb = sender.color.usingColorSpace(.deviceRGB) else { return }
        let hex = String(format: "#%02X%02X%02X", Int((min(1, max(0, rgb.redComponent)) * 255).rounded()), Int((min(1, max(0, rgb.greenComponent)) * 255).rounded()), Int((min(1, max(0, rgb.blueComponent)) * 255).rounded()))
        var candidate = settings
        if sender.identifier?.rawValue == "backgroundHex" { candidate.backgroundHex = hex }
        else { candidate.accentHex = hex }
        apply(candidate)
    }
    @objc private func resetDefaults() {
        guard !storageBusy else { return }
        recorders.values.forEach { $0.stopRecording() }
        guard onConfirmReset?() ?? confirmReset() else { return }
        displayedHistoryLimit = nil
        if apply(AppSettings()) {
            pageErrors.removeAll()
            refreshPageErrors()
        }
    }
    private func confirmReset() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Reset all settings?"
        alert.informativeText = "Shortcuts, appearance, startup preferences and the history limit will return to defaults.\n\nSaved history and Launch at login are unchanged."
        alert.addButton(withTitle: "Reset Settings")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private func settingsColor(_ hex: String) -> NSColor {
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
}
