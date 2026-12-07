import AppKit

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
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
    private var settings: AppSettings
    private let onChange: (AppSettings) -> String?
    private var recorders: [String: ShortcutRecorder] = [:]
    private var checkboxes: [String: NSButton] = [:]
    private var sliders: [String: NSSlider] = [:]
    private var sliderLabels: [String: NSTextField] = [:]
    private var colorWells: [String: NSColorWell] = [:]
    private var errorLabels: [NSTextField] = []
    private let themePopup = NSPopUpButton()
    private let surfacePopup = NSPopUpButton()
    private var launchAtLoginEnabled = false
    private var launchAtLoginCanChange = false
    private var launchAtLoginNeedsApproval = false
    private var loginStatus: NSTextField?
    private var loginItemsButton: NSButton?

    init(settings: AppSettings, onChange: @escaping (AppSettings) -> String?) {
        self.settings = settings.normalized()
        self.onChange = onChange
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Mnevo Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        let general = NSTabViewItem(viewController: generalPage())
        general.label = "General"
        general.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "General")
        let appearance = NSTabViewItem(viewController: appearancePage())
        appearance.label = "Appearance"
        appearance.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "Appearance")
        tabs.addTabViewItem(general)
        tabs.addTabViewItem(appearance)
        window.contentViewController = tabs
        window.center()
        refresh()
    }
    required init?(coder: NSCoder) { nil }
    func update(_ settings: AppSettings) {
        self.settings = settings.normalized()
        refresh()
    }
    func updateLaunchAtLogin(enabled: Bool, note: String, canChange: Bool = true, needsApproval: Bool = false) {
        launchAtLoginEnabled = enabled
        launchAtLoginCanChange = canChange
        launchAtLoginNeedsApproval = needsApproval
        loginStatus?.stringValue = note
        loginStatus?.isHidden = note.isEmpty
        refresh()
    }
    func windowWillClose(_ notification: Notification) { recorders.values.forEach { $0.stopRecording() } }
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
    private func page(_ content: [NSView]) -> NSViewController {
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
        stack.spacing = 15
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let reset = NSButton(title: "Reset Defaults", target: self, action: #selector(resetDefaults))
        reset.bezelStyle = .rounded
        reset.setContentHuggingPriority(.required, for: .horizontal)
        let error = label("", secondary: true)
        error.textColor = .systemRed
        error.maximumNumberOfLines = 2
        error.setContentHuggingPriority(.defaultLow, for: .horizontal)
        error.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        error.isHidden = true
        error.identifier = NSUserInterfaceItemIdentifier("settingsError")
        errorLabels.append(error)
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
        recorders[key] = recorder
        let clear = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear \(title) shortcut") ?? NSImage(), target: self, action: #selector(clearShortcut(_:)))
        clear.identifier = NSUserInterfaceItemIdentifier(key)
        clear.isBordered = false
        clear.toolTip = "Disable \(title.lowercased()) shortcut"
        clear.setAccessibilityLabel("Clear \(title) shortcut")
        clear.widthAnchor.constraint(equalToConstant: 24).isActive = true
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
        status.isHidden = true
        loginStatus = status
        let loginItems = NSButton(title: "Login Items Settings…", target: self, action: #selector(openLoginItemsSettings))
        loginItems.bezelStyle = .rounded
        loginItems.identifier = NSUserInterfaceItemIdentifier("loginItemsSettings")
        loginItems.setContentHuggingPriority(.required, for: .horizontal)
        loginItemsButton = loginItems
        let loginItemsGroup = NSStackView(views: [loginItems, NSView()])
        return page([
            heading("Startup"),
            row("", checkbox("Show icon in menu bar", key: "showMenuBarIcon")),
            row("", checkbox("Open history when Mnevo starts", key: "openHistoryOnLaunch")),
            row("", login),
            status,
            row("", loginItemsGroup),
            label("When the icon is hidden, use your Open history shortcut or reopen Mnevo from Finder to open Settings.", secondary: true),
            separator(),
            heading("Keyboard shortcuts"),
            label("Click a shortcut, then press the keys you want. Escape cancels; the clear button disables that shortcut.", secondary: true),
            shortcutRow("Open history", key: "open", value: settings.openShortcut),
            shortcutRow("Preview", key: "preview", value: settings.previewShortcut),
            shortcutRow("Delete", key: "delete", value: settings.deleteShortcut),
            separator(),
            heading("Hover preview"),
            row("", checkbox("Show a preview when the pointer stays still", key: "hoverPreview")),
            slider("hoverDelay", minimum: 1, maximum: 5, step: 0.5, title: "Delay"),
            label("Moving the pointer restarts the delay. The keyboard preview shortcut opens it immediately. Return, Escape, arrow keys and ⌘1–9 remain available for navigation.", secondary: true)
        ])
    }
    private func appearancePage() -> NSViewController {
        themePopup.addItems(withTitles: ["System", "Light", "Dark"])
        themePopup.identifier = NSUserInterfaceItemIdentifier("theme")
        themePopup.target = self; themePopup.action = #selector(pickTheme(_:))
        surfacePopup.addItems(withTitles: ["Solid", "Frosted", "Liquid Glass"])
        surfacePopup.identifier = NSUserInterfaceItemIdentifier("surface")
        surfacePopup.target = self; surfacePopup.action = #selector(pickSurface(_:))
        let custom = checkbox("Use custom color", key: "useCustomBackground")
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
        let glassNote: String
        if #available(macOS 26, *) { glassNote = "Liquid Glass uses the native macOS material. Reduce Transparency is respected." }
        else { glassNote = "Liquid Glass requires macOS 26. Earlier versions use Frosted. Reduce Transparency is respected." }
        return page([
            row("Theme:", themePopup),
            row("Surface:", surfacePopup),
            label(glassNote, secondary: true),
            row("Background:", backgroundGroup),
            row("Selection:", accentGroup),
            slider("opacity", minimum: 0.65, maximum: 1, step: 0.05, title: "Opacity"),
            slider("cornerRadius", minimum: 0, maximum: 24, step: 1, title: "Corner radius"),
            slider("popupWidth", minimum: 420, maximum: 720, step: 20, title: "Popup width"),
            slider("fontSize", minimum: 12, maximum: 18, step: 1, title: "Text size"),
            row("", checkbox("Show image thumbnails", key: "showThumbnails"))
        ])
    }
    private func apply(_ candidate: AppSettings) {
        let normalized = candidate.normalized()
        if let error = normalized.validationError() ?? onChange(normalized) {
            errorLabels.forEach { $0.stringValue = error; $0.isHidden = false }
        } else {
            settings = normalized
            errorLabels.forEach { $0.stringValue = ""; $0.isHidden = true }
        }
        refresh()
    }
    private func refresh() {
        recorders["open"]?.shortcut = settings.openShortcut
        recorders["preview"]?.shortcut = settings.previewShortcut
        recorders["delete"]?.shortcut = settings.deleteShortcut
        checkboxes["hoverPreview"]?.state = settings.hoverPreview ? .on : .off
        checkboxes["useCustomBackground"]?.state = settings.useCustomBackground ? .on : .off
        checkboxes["showThumbnails"]?.state = settings.showThumbnails ? .on : .off
        checkboxes["showMenuBarIcon"]?.state = settings.showMenuBarIcon ? .on : .off
        checkboxes["openHistoryOnLaunch"]?.state = settings.openHistoryOnLaunch ? .on : .off
        checkboxes["launchAtLogin"]?.state = launchAtLoginNeedsApproval ? .mixed : (launchAtLoginEnabled ? .on : .off)
        checkboxes["launchAtLogin"]?.isEnabled = launchAtLoginCanChange
        loginItemsButton?.isEnabled = launchAtLoginCanChange && onOpenLoginItemsSettings != nil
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
                errorLabels.forEach { $0.stringValue = error; $0.isHidden = false }
            } else {
                errorLabels.forEach { $0.stringValue = ""; $0.isHidden = true }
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
        recorders.values.forEach { $0.stopRecording() }
        apply(AppSettings())
    }
}

private func settingsColor(_ hex: String) -> NSColor {
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
}
