import AppKit
import Carbon
import ServiceManagement

final class HistoryTable: NSTableView {
    var shortcutHandler: ((NSEvent) -> Bool)?
    var copySelection: (() -> Void)?
    var deleteSelection: (() -> Void)?
    var previewSelection: (() -> Void)?
    var hover: ((Int?) -> Void)?
    var didScroll: (() -> Void)?
    override func scrollWheel(with event: NSEvent) { didScroll?(); super.scrollWheel(with: event) }
    private var hoverTracking: NSTrackingArea?
    override func updateTrackingAreas() {
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(tracking)
        hoverTracking = tracking
        super.updateTrackingAreas()
    }
    override func mouseMoved(with event: NSEvent) {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        hover?(row >= 0 ? row : nil)
    }
    override func mouseExited(with event: NSEvent) { hover?(nil) }
    override func keyDown(with event: NSEvent) {
        if shortcutHandler?(event) == true { return }
        if event.keyCode == 36 { copySelection?() }
        else if event.keyCode == 124 { previewSelection?() }
        else if event.keyCode == 53 { window?.orderOut(nil) }
        else { super.keyDown(with: event) }
    }
}

final class App: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate, NSMenuItemValidation {
    let clipboard: NSPasteboard
    let settingsStore: SettingsStore?
    var settings: AppSettings
    var settingsWindow: SettingsWindowController?
    var helpWindow: HelpWindowController?
    var openShortcutIssue: String?
    var captureIssue: String?
    init(clipboard: NSPasteboard = .general, settingsStore: SettingsStore? = nil) {
        self.clipboard = clipboard
        self.settingsStore = settingsStore
        self.settings = settingsStore?.value ?? AppSettings()
        super.init()
    }
    func applySettings(_ candidate: AppSettings) -> String? {
        let value = candidate.normalized()
        if let error = value.validationError() { return error }
        if !preview && (value.openShortcut != settings.openShortcut || openShortcutIssue != nil) {
            if let error = replaceOpenShortcut(value.openShortcut) { return error }
            openShortcutIssue = nil
        }
        let limitChanged = value.historyLimit != settings.historyLimit
        settings = value
        settingsStore?.save(value)
        if limitChanged { configureHistoryLimit(value.historyLimit) }
        statusItem?.isVisible = value.showMenuBarIcon
        applyAppearance()
        closePreview()
        settingsWindow?.update(value)
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        updateHistoryStatus()
        return nil
    }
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
        clearButton?.contentTintColor = settings.bodyColor
        newest.contentTintColor = settings.bodyColor
        older.contentTintColor = settings.bodyColor
        table.reloadData()
        if !rows.isEmpty { table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count)) }
    }
    func releaseHotkeys() {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = nil
        registeredShortcut = nil
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }
    deinit {
        releaseHotkeys()
        if let accessibilityObserver { NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver) }
    }
    let queue = DispatchQueue(label: "clipkeep.storage", qos: .userInitiated)
    var storage: Storage!
    var statusItem: NSStatusItem!
    var hotkey: EventHotKeyRef?
    var registeredShortcut: KeyboardShortcut?
    var eventHandler: EventHandlerRef?
    var timer: Timer?
    var panel: NSPanel!
    var clearButton: NSButton?
    let search = NSSearchField()
    let table = HistoryTable()
    let message = NSTextField(labelWithString: "")
    let older = NSButton(title: "Older", target: nil, action: nil)
    let newest = NSButton(title: "Newest", target: nil, action: nil)
    let retryButton = NSButton(title: "Try Again", target: nil, action: nil)
    var hasMore = false
    var historyLoadFailed = false
    var requestedQuery: String?
    var rows: [Entry] = []
    var lastCount = 0
    var recording = true
    var capturePending = false
    var restoring = false
    var resultsReady = false
    var renderedQuery: String?
    var renderedCursor: Int64 = -1
    var copyAfterSearch = false
    var cursor: Int64 = 0
    var pendingHistoryPoint: NSPoint?
    var storageOperationPending = false
    var storageRefreshPending = false
    var pendingSearch: DispatchWorkItem?
    var generation = 0
    var previousApp: NSRunningApplication?
    let images = NSCache<NSNumber, NSImage>()
    var pendingImages: [Int64: Int] = [:]
    var imageGeneration = 0
    var keyMonitor: Any?
    var accessibilityObserver: NSObjectProtocol?
    let emptyLabel = NSTextField(labelWithString: "Copy something to start your history.")
    let optionsButton = NSButton()
    let optionsMenu = NSMenu()
    let statusMenu = NSMenu(title: "Mnevo")
    var previewPane: PreviewPane?
    var pendingPreview: DispatchWorkItem?
    var previewGeneration = 0
    var hoveredID: Int64?
    var shownPreviewID: Int64?
    let preview = CommandLine.arguments.contains("--preview")

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let path = try mnevoStoragePath(preview: preview)
            if path != ":memory:" {
                let base = URL(fileURLWithPath: path).deletingLastPathComponent().path
                try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: base)
            }
            storage = try Storage(path: path)
            if path != ":memory:" { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path) }
            setupWindow()
            setupMenu()
            installMainMenu()
            images.countLimit = 32
            images.totalCostLimit = 4 * 1024 * 1024
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.panel.isKeyWindow else { return event }
                if self.handleLocalShortcut(event) { return nil }
                guard self.resultsReady, event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command,
                      let value = event.charactersIgnoringModifiers, let number = Int(value), (1...9).contains(number), self.rows.count >= number else { return event }
                self.table.selectRowIndexes(IndexSet(integer: number - 1), byExtendingSelection: false)
                self.copySelected(nil)
                return nil
            }
            if preview {
                recording = false
                let example = Capture(title: "Project notes — local history, loaded on demand", kind: "Rich text", formats: [
                    ClipFormat(item: 0, kind: "public.utf8-plain-text", data: Data("Project notes — local history, loaded on demand".utf8)),
                    ClipFormat(item: 0, kind: "public.rtf", data: Data("{\\rtf1 Project notes}".utf8))])
                try storage.save(example)
                for title in ["https://github.com/p0deje/Maccy", "A small idea for tomorrow", "file:///Users/you/Documents/notes.pdf"] {
                    let kind = title.hasPrefix("file:") ? "public.file-url" : "public.utf8-plain-text"
                    try storage.save(Capture(title: title, kind: kind == "public.file-url" ? "Files" : "Text", formats: [ClipFormat(item: 0, kind: kind, data: Data(title.utf8))]))
                }
                if let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 144, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let pixels = bitmap.bitmapData {
                    for y in 0..<144 {
                        for x in 0..<256 {
                            let offset = y * bitmap.bytesPerRow + x * 4
                            let card = x > 28 && x < 228 && y > 20 && y < 124
                            let line = card && x < 194 && x > 48 && ((y > 46 && y < 53) || (y > 68 && y < 73) || (y > 87 && y < 92))
                            pixels[offset] = line ? 211 : card ? 42 : 24
                            pixels[offset + 1] = line ? 221 : card ? 61 : 31
                            pixels[offset + 2] = line ? 237 : card ? 94 : 47
                            pixels[offset + 3] = 255
                        }
                    }
                    if let png = bitmap.representation(using: .png, properties: [:]) {
                        var image = Capture(title: "Example image", kind: "Image", formats: [ClipFormat(item: 0, kind: "public.png", data: png)])
                        image.thumbnail = png
                        image.preview = png
                        image.previewKind = "image"
                        image.detail = "256 × 144 · Example image"
                        try storage.save(image)
                    }
                }
            } else {
                lastCount = clipboard.changeCount
                setupHotkey()
                timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.poll() }
                timer?.tolerance = 0.1
            }
            configureHistoryLimit(settings.historyLimit)
            updateRecordingPresentation()
            if preview || settings.openHistoryOnLaunch { showHistory(nil) }
        } catch { showFatal(error) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settings.showMenuBarIcon { showHistory(nil) }
        else { openSettings(nil) }
        return false
    }
    func applicationDidResignActive(_ notification: Notification) {
        copyAfterSearch = false
        closePreview()
        releaseThumbnails()
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        pendingSearch?.cancel()
        releaseHotkeys()
        queue.sync { _ = try? storage?.json("checkpoint", as: [String: String].self) }
        if preview { clipboard.releaseGlobally() }
    }
    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Mnevo clipboard history")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.toolTip = "Mnevo — click for history, right-click for options"
        func action(_ menu: NSMenu, _ title: String, _ selector: Selector, key: String = "") {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            item.target = self
        }
        action(optionsMenu, "Settings…", #selector(openSettings(_:)), key: ",")
        optionsMenu.addItem(.separator())
        action(optionsMenu, "Newest Items", #selector(newestPage(_:)))
        action(optionsMenu, "Older Items", #selector(olderPage(_:)))
        action(optionsMenu, "Delete Selected", #selector(deleteSelected(_:)))
        action(optionsMenu, "Preview Selected", #selector(previewSelected(_:)))
        optionsMenu.addItem(.separator())
        action(optionsMenu, "Pause Recording", #selector(toggleRecording(_:)))
        action(optionsMenu, "Storage Info", #selector(storageInfo(_:)))
        action(optionsMenu, "Quick Guide…", #selector(openGuide(_:)))
        action(optionsMenu, "About Mnevo", #selector(about(_:)))
        action(statusMenu, "Open History", #selector(showHistory(_:)))
        statusMenu.addItem(.separator())
        action(statusMenu, "Settings…", #selector(openSettings(_:)), key: ",")
        action(statusMenu, "Pause Recording", #selector(toggleRecording(_:)))
        action(statusMenu, "Storage Info", #selector(storageInfo(_:)))
        action(statusMenu, "Clear History…", #selector(clearHistory(_:)))
        statusMenu.addItem(.separator())
        action(statusMenu, "Quick Guide…", #selector(openGuide(_:)))
        action(statusMenu, "About Mnevo", #selector(about(_:)))
        for menu in [optionsMenu, statusMenu] {
            menu.addItem(.separator())
            let quit = menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            quit.target = NSApplication.shared
        }
        statusItem.isVisible = settings.showMenuBarIcon
    }
    @objc func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApplication.shared.currentEvent
        if event?.type == .rightMouseUp || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true) {
            panel?.orderOut(nil)
            statusMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
        } else {
            showHistory(nil)
        }
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleRecording(_:)) {
            menuItem.title = recording ? "Pause Recording" : "Resume Recording"
            return !preview
        }
        if menuItem.action == #selector(clearHistory(_:)) { return !storageOperationPending && !restoring && !knownEmptyHistory }
        if menuItem.action == #selector(deleteSelected(_:)) || menuItem.action == #selector(previewSelected(_:)) { return canUseSelection }
        if menuItem.action == #selector(olderPage(_:)) { return resultsReady && hasMore && !storageOperationPending }
        if menuItem.action == #selector(newestPage(_:)) { return resultsReady && cursor > 0 && !storageOperationPending }
        if menuItem.action == #selector(closeFrontWindow(_:)) { return NSApplication.shared.keyWindow != nil && NSApplication.shared.modalWindow == nil }
        return true
    }
    func installMainMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Mnevo")
        let about = appMenu.addItem(withTitle: "About Mnevo", action: #selector(about(_:)), keyEquivalent: "")
        about.target = self
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(withTitle: "Quit Mnevo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApplication.shared
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        menu.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        let close = windowMenu.addItem(withTitle: "Close Window", action: #selector(closeFrontWindow(_:)), keyEquivalent: "w")
        close.target = self
        windowItem.submenu = windowMenu
        menu.addItem(windowItem)
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let guide = helpMenu.addItem(withTitle: "Mnevo Quick Guide", action: #selector(openGuide(_:)), keyEquivalent: "")
        guide.target = self
        helpItem.submenu = helpMenu
        menu.addItem(helpItem)
        NSApplication.shared.windowsMenu = windowMenu
        NSApplication.shared.helpMenu = helpMenu
        NSApplication.shared.mainMenu = menu
    }
    @objc func closeFrontWindow(_ sender: Any?) {
        guard NSApplication.shared.modalWindow == nil, let window = NSApplication.shared.keyWindow else { return }
        if window === previewPane { closePreview(); panel?.makeKeyAndOrderFront(nil) }
        else if window === panel { panel.orderOut(nil) }
        else { window.performClose(sender) }
    }
    func focusModalWindow() -> Bool {
        guard let modal = NSApplication.shared.modalWindow else { return false }
        NSApplication.shared.activate(ignoringOtherApps: true)
        modal.makeKeyAndOrderFront(nil)
        return true
    }
    @objc func openGuide(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        closePreview()
        panel?.orderOut(nil)
        if helpWindow == nil {
            var guideSettings = settings
            if openShortcutIssue != nil { guideSettings.openShortcut = nil }
            helpWindow = HelpWindowController(settings: guideSettings, recording: recording || preview)
            helpWindow?.onClose = { [weak self] in self?.helpWindow = nil }
            helpWindow?.onOpenSettings = { [weak self] in self?.openSettings(nil) }
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        helpWindow?.showWindow(nil)
        helpWindow?.window?.makeKeyAndOrderFront(nil)
    }
    @objc func openSettings(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        helpWindow?.close()
        closePreview()
        panel?.orderOut(nil)
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(settings: settings) { [weak self] candidate in
                self?.applySettings(candidate)
            }
            settingsWindow?.onClose = { [weak self] in self?.settingsWindow = nil }
            settingsWindow?.onRecordingChanged = { [weak self] recording in
                guard let self, !self.preview else { return }
                if recording {
                    if let hotkey = self.hotkey { UnregisterEventHotKey(hotkey) }
                    self.hotkey = nil
                    self.registeredShortcut = nil
                } else {
                    self.openShortcutIssue = self.replaceOpenShortcut(self.settings.openShortcut)
                    self.settingsWindow?.updateOpenShortcutIssue(self.openShortcutIssue)
                    self.updateHistoryStatus()
                }
            }
            settingsWindow?.onLaunchAtLoginChange = { [weak self] enabled in self?.setLaunchAtLogin(enabled) }
            settingsWindow?.onOpenLoginItemsSettings = { SMAppService.openSystemSettingsLoginItems() }
            settingsWindow?.onWindowBecameKey = { [weak self] in
                self?.refreshLoginItemSettings()
                self?.refreshStorageUsage()
            }
            settingsWindow?.onRefreshStorage = { [weak self] in self?.refreshStorageUsage() }
            settingsWindow?.onApplyHistoryLimit = { [weak self] in self?.applyHistoryLimit($0) }
            settingsWindow?.onCompactStorage = { [weak self] in self?.compactStorage() }
            settingsWindow?.onClearStorage = { [weak self] in self?.clearHistory(nil) }
            settingsWindow?.onRevealStorage = { [weak self] in
                guard let path = self?.storage?.path, path != ":memory:" else { return }
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            if storageOperationPending {
                settingsWindow?.setStorageBusy(true, message: "Updating storage…")
            }
        }
        settingsWindow?.update(settings)
        settingsWindow?.updateOpenShortcutIssue(openShortcutIssue)
        refreshLoginItemSettings()
        refreshStorageUsage()
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
    }
    func refreshLoginItemSettings() {
        guard !preview, Bundle.main.bundleURL.pathExtension == "app" else {
            settingsWindow?.updateLaunchAtLogin(enabled: false, note: "Launch at login is available in the regular Mnevo app.", canChange: false)
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            settingsWindow?.updateLaunchAtLogin(enabled: true, note: "Mnevo will start when you sign in.")
        case .requiresApproval:
            settingsWindow?.updateLaunchAtLogin(enabled: true, note: "Allow Mnevo in Login Items Settings to finish enabling it.", needsApproval: true)
        case .notRegistered, .notFound:
            // A new app may have no login-item record until its first registration.
            settingsWindow?.updateLaunchAtLogin(enabled: false, note: "Start Mnevo automatically when you sign in.")
        @unknown default:
            settingsWindow?.updateLaunchAtLogin(enabled: false, note: "The login item status is unavailable.", canChange: false)
        }
    }
    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        guard !preview, Bundle.main.bundleURL.pathExtension == "app" else { return "Open Mnevo.app to change launch at login." }
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled && service.status != .requiresApproval { try service.register() }
            } else if service.status != .notRegistered {
                try service.unregister()
            }
            refreshLoginItemSettings()
            return nil
        } catch {
            refreshLoginItemSettings()
            if enabled && service.status == .requiresApproval { return nil }
            return "Could not change launch at login: \(error.localizedDescription)"
        }
    }
    func handleLocalShortcut(_ event: NSEvent) -> Bool {
        let editingSearch = (panel?.firstResponder as? NSTextView)?.isFieldEditor == true
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let functionKeys: Set<UInt16> = [122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90]
        let nativeEdit = flags.contains(.command) && [UInt16(0),6,7,8,9,16,51,117].contains(event.keyCode)
        let textInput = !flags.contains(.command) && !functionKeys.contains(event.keyCode) &&
            (flags.contains(.option) || (!flags.contains(.control) || event.keyCode != 49))
        let protectsSearch = editingSearch && (nativeEdit || textInput)
        if settings.previewShortcut?.matches(event) == true && !protectsSearch {
            previewSelected(nil)
            return true
        }
        if settings.deleteShortcut?.matches(event) == true && !protectsSearch {
            if resultsReady { deleteSelected(nil) }
            return true
        }
        return false
    }
    @objc func openOptions(_ sender: NSButton) {
        optionsMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }
    @objc func about(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        closePreview()
        panel?.orderOut(nil)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSMutableAttributedString(
            string: "Local clipboard history for macOS.\n\nGitHub: kxrxh/mnevo",
            attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
        credits.addAttribute(.link, value: URL(string: "https://github.com/kxrxh/mnevo")!,
                             range: (credits.string as NSString).range(of: "kxrxh/mnevo"))
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.applicationName: "Mnevo", .credits: credits]
        if let url = Bundle.main.url(forResource: "Mnevo", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            options[.applicationIcon] = icon
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.keyWindow?.center()
    }
    @objc func clearHistory(_ sender: Any?) {
        guard !storageOperationPending else { return }
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This removes all saved items from Mnevo."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard beginStorageWork("Clearing history…") else { return }
        queue.async { [self] in
            do {
                _ = try storage.json("clear", as: [String: String].self)
                DispatchQueue.main.async {
                    self.images.removeAllObjects()
                    self.cursor = 0
                    self.reload()
                    self.finishStorageWork(message: "History cleared.")
                }
            } catch { DispatchQueue.main.async { self.finishStorageWork(error: error) } }
        }
    }
    func configureHistoryLimit(_ limit: Int) {
        guard let storage else { return }
        queue.async { [weak self] in
            do { try storage.setHistoryLimit(limit) }
            catch { DispatchQueue.main.async { self?.message.stringValue = error.localizedDescription } }
        }
    }
    func refreshStorageUsage() {
        guard let storage, !storageRefreshPending else { return }
        storageRefreshPending = true
        queue.async { [weak self] in
            let result = Result { try storage.usage() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.storageRefreshPending = false
                switch result {
                case .success(let usage): self.settingsWindow?.updateStorageUsage(usage)
                case .failure(let error): self.settingsWindow?.setStorageBusy(self.storageOperationPending, error: error.localizedDescription)
                }
            }
        }
    }
    func beginStorageWork(_ message: String) -> Bool {
        guard storage != nil, !storageOperationPending else { return false }
        storageOperationPending = true
        closePreview()
        updateHistoryStatus()
        settingsWindow?.setStorageBusy(true, message: message)
        return true
    }
    func finishStorageWork(message: String = "", error: Error? = nil) {
        storageOperationPending = false
        updateHistoryStatus()
        if let error { self.message.stringValue = error.localizedDescription }
        settingsWindow?.setStorageBusy(false, message: message, error: error?.localizedDescription)
        refreshStorageUsage()
    }
    func applyHistoryLimit(_ limit: Int) {
        guard (0...1_000_000).contains(limit), beginStorageWork("Checking history limit…") else { return }
        queue.async { [self] in
            let plan = Result { try storage.removalsForLimit(limit) }
            DispatchQueue.main.async { [self] in
                switch plan {
                case .failure(let error): finishStorageWork(error: error)
                case .success(let count):
                    if count > 0 {
                        let alert = NSAlert()
                        alert.messageText = "Limit history to \(limit) items?"
                        alert.informativeText = "This will remove older items from your history (currently \(count) over the limit). Future captures will also respect this limit. Removed items cannot be restored."
                        alert.addButton(withTitle: "Apply Limit")
                        alert.addButton(withTitle: "Cancel")
                        guard alert.runModal() == .alertFirstButtonReturn else { finishStorageWork(); return }
                    }
                    settingsWindow?.setStorageBusy(true, message: "Applying history limit…")
                    queue.async { [self] in
                        let result = Result { try storage.setHistoryLimit(limit) }
                        DispatchQueue.main.async { [self] in
                            switch result {
                            case .failure(let error): finishStorageWork(error: error)
                            case .success:
                                settings.historyLimit = limit
                                settingsStore?.save(settings)
                                settingsWindow?.update(settings)
                                images.removeAllObjects()
                                cursor = 0
                                reload()
                                finishStorageWork(message: "History limit saved.")
                            }
                        }
                    }
                }
            }
        }
    }
    func compactStorage() {
        guard beginStorageWork("Freeing unused space…") else { return }
        queue.async { [self] in
            let result = Result { try storage.compact() }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success: finishStorageWork(message: "Cleanup complete.")
                case .failure(let error): finishStorageWork(error: error)
                }
            }
        }
    }
    func setupHotkey() {
        openShortcutIssue = replaceOpenShortcut(settings.openShortcut)
        updateHistoryStatus()
    }
    func replaceOpenShortcut(_ shortcut: KeyboardShortcut?) -> String? {
        if shortcut == registeredShortcut && (shortcut == nil || hotkey != nil) { return nil }
        guard let shortcut else {
            if let hotkey { UnregisterEventHotKey(hotkey) }
            hotkey = nil
            registeredShortcut = nil
            return nil
        }
        if eventHandler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let callback: EventHandlerUPP = { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                Unmanaged<App>.fromOpaque(context).takeUnretainedValue().showHistory(at: NSEvent.mouseLocation)
                return noErr
            }
            let installed = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type,
                Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
            guard installed == noErr else { return "Global shortcuts are unavailable. Use the menu-bar icon." }
        }
        var replacement: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: OSType(0x4D4E4556), id: 1)
        let result = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, identifier,
                                       GetApplicationEventTarget(), 0, &replacement)
        guard result == noErr else { return "\(shortcut.displayName) is already in use or unavailable. Choose another Open shortcut." }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = replacement
        registeredShortcut = shortcut
        return nil
    }
    func setupWindow() {
        if accessibilityObserver == nil {
            accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.applyAppearance()
                self.previewPane?.applyAppearance(self.settings)
            }
        }
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        panel = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: min(640, screenHeight - 60)), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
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
        let surface = AppearanceSurface()
        surface.apply(settings)
        panel.contentView = surface
        let content = surface.content
        (panel as? HistoryPanel)?.onHide = { [weak self] in
            self?.copyAfterSearch = false
            self?.closePreview()
            self?.releaseThumbnails()
        }
        panel.acceptsMouseMovedEvents = true
        panel.delegate = self
        search.placeholderString = "Search…"
        search.font = .systemFont(ofSize: 14)
        search.focusRingType = .none
        search.delegate = self
        search.target = self
        search.action = #selector(searchChanged(_:))
        search.sendsSearchStringImmediately = true
        search.setAccessibilityLabel("Search clipboard history")
        optionsButton.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More options")
        optionsButton.isBordered = false
        optionsButton.target = self
        optionsButton.action = #selector(openOptions(_:))
        optionsButton.toolTip = "More options"
        let header = NSStackView(views: [search, optionsButton])
        header.orientation = .horizontal
        header.spacing = 10
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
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
        table.hover = { [weak self] row in
            guard let self, self.settings.hoverPreview, !self.storageOperationPending, !self.restoring else { return }
            self.hoverRow(row, delay: self.settings.hoverDelay)
        }
        table.didScroll = { [weak self] in self?.closePreview() }
        table.previewSelection = { [weak self] in
            guard let self, self.rows.indices.contains(self.table.selectedRow) else { return }
            self.hoverRow(self.table.selectedRow, delay: 0, focus: true)
        }
        table.setAccessibilityLabel("Clipboard history entries")
        scroll.documentView = table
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
        content.addSubview(emptyState)
        let separator = NSBox()
        separator.boxType = .separator
        let clear = NSButton(title: "Clear History…", target: self, action: #selector(clearHistory(_:)))
        clearButton = clear
        clear.isBordered = false
        clear.font = .systemFont(ofSize: 12)
        clear.toolTip = "Remove all saved clipboard items. You will be asked to confirm."
        newest.target = self
        newest.action = #selector(newestPage(_:))
        newest.identifier = NSUserInterfaceItemIdentifier("newestHistory")
        newest.toolTip = "Show the newest matching items"
        older.target = self
        older.action = #selector(olderPage(_:))
        older.identifier = NSUserInterfaceItemIdentifier("olderHistory")
        older.toolTip = "Show the next page of older matching items"
        for button in [clear, newest, older] {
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
        let footer = NSStackView(views: [clear, newest, older, message])
        footer.orientation = .horizontal
        footer.distribution = .fill
        footer.spacing = 10
        for view in [header, scroll, separator, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            emptyState.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            emptyState.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            emptyState.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyLabel.widthAnchor.constraint(equalTo: emptyState.widthAnchor),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            header.heightAnchor.constraint(equalToConstant: 28),
            optionsButton.widthAnchor.constraint(equalToConstant: 24),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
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
    var knownEmptyHistory: Bool { resultsReady && renderedQuery == "" && renderedCursor == 0 && rows.isEmpty }
    var canUseSelection: Bool { resultsReady && !restoring && !storageOperationPending && rows.indices.contains(table.selectedRow) }
    func refreshHistoryControls() {
        let paging = hasMore || cursor > 0
        newest.isHidden = !paging
        older.isHidden = !paging
        newest.isEnabled = resultsReady && cursor > 0 && !storageOperationPending && !restoring
        older.isEnabled = resultsReady && hasMore && !storageOperationPending && !restoring
        clearButton?.isEnabled = !storageOperationPending && !restoring && !knownEmptyHistory
        table.isEnabled = resultsReady && !storageOperationPending && !restoring
    }
    func updateHistoryStatus() {
        refreshHistoryControls()
        if storageOperationPending { message.stringValue = "Updating history…" }
        else if restoring { message.stringValue = "Copying…" }
        else if historyLoadFailed { message.stringValue = search.stringValue.utf8.count > 1024 ? "Use a shorter search" : "Couldn’t load history" }
        else if !resultsReady { message.stringValue = "Searching…" }
        else if preview { message.stringValue = "Preview · recording off" }
        else if openShortcutIssue != nil { message.stringValue = "Open shortcut unavailable · ⌘, for settings" }
        else if !recording { message.stringValue = rows.isEmpty ? "Paused · use More to resume" : "Paused · Return to copy" }
        else if captureIssue != nil { message.stringValue = "Last copy wasn’t saved" }
        else if knownEmptyHistory { message.stringValue = settings.openShortcut.map { "Open with \($0.displayName)" } ?? "Settings: ⌘," }
        else if rows.isEmpty { message.stringValue = cursor > 0 ? "Use Newest to go back" : "Try another search" }
        else { message.stringValue = "Return to copy · ⌘V to paste" }
        if !historyLoadFailed { message.toolTip = openShortcutIssue ?? (recording && !preview ? captureIssue : nil) ?? message.stringValue }
    }
    func updateRecordingPresentation() {
        let paused = !recording && !preview
        statusItem?.button?.image = NSImage(systemSymbolName: paused ? "pause.circle" : "clipboard", accessibilityDescription: paused ? "Mnevo — recording paused" : "Mnevo clipboard history")
        statusItem?.button?.toolTip = paused ? "Recording paused — right-click to resume" : "Mnevo — click for history, right-click for options"
        updateHistoryStatus()
    }
    @objc func showHistory(_ sender: Any?) {
        showHistory(at: nil)
    }
    func historyScreen(at point: NSPoint?) -> NSScreen? {
        if let point, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) { return screen }
        return panel?.screen ?? NSScreen.main
    }
    func showHistory(at point: NSPoint?) {
        guard !focusModalWindow() else { return }
        copyAfterSearch = false
        pendingHistoryPoint = point
        if let point, let visible = historyScreen(at: point)?.visibleFrame {
            let size = NSSize(width: CGFloat(settings.popupWidth), height: panel.frame.height)
            panel.setFrame(HistoryPanel.frame(at: point, size: size, within: visible), display: false)
        }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        cursor = 0
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        search.selectText(nil)
        reload()
    }
    func poll() {
        guard recording, !capturePending, !restoring else { return }
        let board = clipboard
        guard board.changeCount != lastCount else { return }
        lastCount = board.changeCount
        do {
            let snapshot = try autoreleasepool { try capture(board) }
            guard var snapshot else { return }
            let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            snapshot.detail = source + (snapshot.detail.isEmpty ? "" : " · \(snapshot.detail)")
            capturePending = true
            queue.async { [self] in
                let result = Result { try autoreleasepool { try storage.save(snapshot) } }
                DispatchQueue.main.async { [self] in
                    capturePending = false
                    switch result {
                    case .success:
                        captureIssue = nil
                        if panel.isVisible && cursor == 0 { reload() }
                        if settingsWindow?.window?.isVisible == true && settingsWindow?.isStorageTabSelected == true { refreshStorageUsage() }
                    case .failure(let error): captureIssue = error.localizedDescription; updateHistoryStatus()
                    }
                }
            }
        } catch { captureIssue = error.localizedDescription; updateHistoryStatus() }
    }
    func reload(immediate: Bool = false) {
        closePreview()
        pendingSearch?.cancel()
        generation += 1
        let version = generation, query = search.stringValue, before = cursor
        requestedQuery = query
        historyLoadFailed = false
        retryButton.isHidden = true
        resultsReady = false
        rows = []
        table.reloadData()
        emptyLabel.isHidden = false
        emptyLabel.stringValue = "Searching…"
        updateHistoryStatus()
        if query.utf8.count > 1024 {
            showHistoryLoadError(ClipError(message: "Search is limited to 1024 bytes. Try a few words instead."))
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let result = try self.storage.json("list-page", id: before, query: query, as: HistoryPage.self)
                DispatchQueue.main.async { [self] in
                    guard self.generation == version else { return }
                    self.rows = result.entries
                    self.hasMore = result.has_more
                    self.renderedQuery = query
                    self.renderedCursor = before
                    self.resultsReady = true
                    self.resizeHistoryToContents()
                    self.table.reloadData()
                    self.emptyLabel.isHidden = !self.rows.isEmpty
                    self.emptyLabel.stringValue = before > 0 ? "No older items." : query.isEmpty
                        ? (!self.recording && !self.preview ? "Recording is paused." : "Copy text, an image or a file to start.")
                        : "No matching items."
                    if !self.rows.isEmpty { self.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
                    self.updateHistoryStatus()
                    if self.copyAfterSearch {
                        self.copyAfterSearch = false
                        self.copySelected(nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == version else { return }
                    self.showHistoryLoadError(error)
                }
            }
        }
        pendingSearch = work
        queue.asyncAfter(deadline: .now() + (immediate ? 0 : 0.12), execute: work)
    }
    func resizeHistoryToContents() {
        let contentHeight = rows.reduce(CGFloat(90)) { $0 + ($1.has_thumbnail && settings.showThumbnails ? 64 : 30) }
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
    func showHistoryLoadError(_ error: Error) {
        rows = []
        resultsReady = false
        copyAfterSearch = false
        hasMore = false
        historyLoadFailed = true
        resizeHistoryToContents()
        table.reloadData()
        emptyLabel.isHidden = false
        let longSearch = search.stringValue.utf8.count > 1024
        emptyLabel.stringValue = longSearch ? "Search is too long." : "Couldn’t load history."
        retryButton.title = longSearch ? "Clear Search" : "Try Again"
        retryButton.isHidden = false
        message.toolTip = error.localizedDescription
        updateHistoryStatus()
    }
    @objc func retryHistory(_ sender: Any?) {
        if search.stringValue.utf8.count > 1024 { search.stringValue = ""; cursor = 0 }
        copyAfterSearch = false
        reload(immediate: true)
    }
    @objc func searchChanged(_ sender: Any?) {
        guard search.stringValue != requestedQuery else { return }
        copyAfterSearch = false
        cursor = 0
        reload()
    }
    func controlTextDidChange(_ notification: Notification) { searchChanged(notification.object) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) { copySelected(nil); return true }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            panel.makeFirstResponder(table)
            if !rows.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { panel.orderOut(nil); return true }
        return false
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { rows[row].has_thumbnail && settings.showThumbnails ? 64 : 30 }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = SelectionRow()
        view.selectionColor = settings.accentColor
        return view
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = rows[row]
        let identifier = NSUserInterfaceItemIdentifier("clip")
        let cell = table.makeView(withIdentifier: identifier, owner: self) as? ClipCell ?? ClipCell()
        cell.identifier = identifier
        let cached = images.object(forKey: NSNumber(value: entry.id))
        cell.configure(entry, shortcut: row + 1, image: cached, settings: settings)
        if panel.isVisible && entry.has_thumbnail && settings.showThumbnails && cached == nil && pendingImages[entry.id] == nil {
            let imageVersion = imageGeneration
            pendingImages[entry.id] = imageVersion
            let version = generation
            queue.async { [self] in
                let bytes = try? storage.data(entry.id, item: 0, kind: "local.clipkeep.thumbnail")
                DispatchQueue.main.async { [self] in
                    guard pendingImages[entry.id] == imageVersion else { return }
                    pendingImages[entry.id] = nil
                    guard imageGeneration == imageVersion, panel.isVisible, settings.showThumbnails else { return }
                    if let bytes, let image = NSImage(data: bytes) {
                        images.setObject(image, forKey: NSNumber(value: entry.id), cost: Int(image.size.width * image.size.height) * 4)
                        if generation == version && rows.indices.contains(row) && rows[row].id == entry.id,
                           let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ClipCell {
                            cell.thumbnailView.image = image
                        }
                    }
                }
            }
        }
        return cell
    }
    func releaseThumbnails() {
        imageGeneration += 1
        pendingImages.removeAll()
        images.removeAllObjects()
        table.enumerateAvailableRowViews { row, _ in
            for column in 0..<row.numberOfColumns {
                (row.view(atColumn: column) as? ClipCell)?.thumbnailView.image = nil
            }
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if NSApplication.shared.keyWindow !== self.panel && NSApplication.shared.keyWindow !== self.previewPane { self.closePreview() }
        }
    }
    func closePreview() {
        pendingPreview?.cancel()
        previewGeneration += 1
        hoveredID = nil
        shownPreviewID = nil
        previewPane?.dismiss()
        previewPane = nil
    }
    func hoverRow(_ row: Int?, delay: TimeInterval? = nil, focus: Bool = false) {
        guard let row, rows.indices.contains(row) else {
            pendingPreview?.cancel()
            hoveredID = nil
            return
        }
        let entry = rows[row]
        if shownPreviewID == entry.id {
            if focus, let pane = previewPane {
                pane.makeKeyAndOrderFront(nil)
                pane.makeFirstResponder(pane.text)
            }
            return
        }
        previewPane?.dismiss()
        previewPane = nil
        shownPreviewID = nil
        hoveredID = entry.id
        if table.selectedRow != row { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        pendingPreview?.cancel()
        previewGeneration += 1
        let version = previewGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.queue.async {
                let info = try? self.storage.json("preview-info", id: entry.id, as: PreviewInfo.self)
                let bytes = info == nil ? nil : try? self.storage.data(entry.id, item: 0, kind: "local.clipkeep.preview")
                DispatchQueue.main.async {
                    guard self.previewGeneration == version, self.panel.isVisible, self.hoveredID == entry.id else { return }
                    self.shownPreviewID = entry.id
                    let pane = self.previewPane ?? PreviewPane()
                    self.previewPane = pane
                    pane.onEscape = { [weak owner = self] in owner?.closePreview() }
                    pane.applyAppearance(self.settings)
                    pane.show(entry: entry, info: info, bytes: bytes, beside: self.panel)
                    if focus {
                        pane.makeKeyAndOrderFront(nil)
                        pane.makeFirstResponder(pane.text)
                    }
                }
            }
        }
        pendingPreview = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay ?? settings.hoverDelay), execute: work)
    }
    @objc func previewSelected(_ sender: Any?) { hoverRow(table.selectedRow, delay: 0, focus: true) }
    @objc func newestPage(_ sender: Any?) { guard resultsReady, !storageOperationPending else { return }; cursor = 0; reload() }
    @objc func olderPage(_ sender: Any?) { guard resultsReady, hasMore, !storageOperationPending, let last = rows.last else { return }; cursor = last.id; reload() }
    @objc func copySelected(_ sender: Any?) {
        guard !restoring, !storageOperationPending else { return }
        if historyLoadFailed { retryHistory(nil); return }
        guard resultsReady && renderedQuery == search.stringValue && renderedCursor == cursor else {
            copyAfterSearch = true
            reload(immediate: true)
            return
        }
        guard rows.indices.contains(table.selectedRow) else { return }
        let id = rows[table.selectedRow].id
        restoring = true
        refreshHistoryControls()
        message.stringValue = "Copying…"
        queue.async { [self] in
            let result = Result { try storage.load(id) }
            DispatchQueue.main.async { [self] in
                defer { restoring = false; refreshHistoryControls() }
                do {
                    let formats = try result.get()
                    try restore(formats, to: clipboard)
                    lastCount = clipboard.changeCount
                    captureIssue = nil
                    panel.orderOut(nil)
                    previousApp?.activate(options: [])
                } catch {
                    message.stringValue = "Couldn’t copy — try again"
                    message.toolTip = error.localizedDescription
                }
            }
        }
    }
    @objc func deleteSelected(_ sender: Any?) {
        guard canUseSelection else { return }
        let id = rows[table.selectedRow].id
        queue.async { [self] in
            do {
                _ = try storage.json("delete", id: id, as: [String: String].self)
                DispatchQueue.main.async { self.reload() }
            } catch { DispatchQueue.main.async { self.message.stringValue = error.localizedDescription } }
        }
    }
    @objc func toggleRecording(_ sender: NSMenuItem) {
        guard !preview else { return }
        recording.toggle()
        lastCount = clipboard.changeCount
        sender.title = recording ? "Pause Recording" : "Resume Recording"
        updateRecordingPresentation()
        if knownEmptyHistory { emptyLabel.stringValue = recording ? "Copy text, an image or a file to start." : "Recording is paused." }
    }
    @objc func storageInfo(_ sender: Any?) {
        openSettings(nil)
        settingsWindow?.selectStorageTab()
    }
    func showFatal(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Mnevo could not start"
        alert.informativeText = error.localizedDescription
        alert.runModal()
        NSApplication.shared.terminate(nil)
    }
}

@main struct Main {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            NSApplication.shared.finishLaunching()
            do { try runNativeTests(); try runStorageTests(); try runStorageSettingsTests(); try runStorageControllerTests(); try runWindowTests(); try runPopupGeometryTests(); try runPointerGeometryTests(); try runPointerPopupTests(); try runControllerTests(); try runSettingsTests(); try runSettingsWindowTests(); try runShortcutRecorderTests(); try runAppearanceTests(); try runStoragePathTests(); try runAppSettingsTests(); try runSearchEditingTests(); try runStartupSettingsTests(); try runReleaseInteractionTests(); try runDwellTests() }
            catch { fputs("FAIL: \(error.localizedDescription)\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let preview = CommandLine.arguments.contains("--preview")
        let suite = ProcessInfo.processInfo.environment["MNEVO_SETTINGS_SUITE"] ?? (preview ? "dev.kxrxh.mnevo.preview" : nil)
        let defaults = suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        let delegate = App(clipboard: preview ? .withUniqueName() : .general, settingsStore: SettingsStore(defaults: defaults))
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
