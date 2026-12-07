import AppKit
import Carbon

final class HistoryTable: NSTableView {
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
        if event.keyCode == 36 { copySelection?() }
        else if event.keyCode == 49 || event.keyCode == 124 { previewSelection?() }
        else if event.keyCode == 51 { deleteSelection?() }
        else if event.keyCode == 53 { window?.orderOut(nil) }
        else { super.keyDown(with: event) }
    }
}

final class App: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    let clipboard: NSPasteboard
    init(clipboard: NSPasteboard = .general) { self.clipboard = clipboard; super.init() }
    let queue = DispatchQueue(label: "clipkeep.storage", qos: .userInitiated)
    var storage: Storage!
    var statusItem: NSStatusItem!
    var hotkey: EventHotKeyRef?
    var eventHandler: EventHandlerRef?
    var timer: Timer?
    var panel: NSPanel!
    let search = NSSearchField()
    let table = HistoryTable()
    let message = NSTextField(labelWithString: "")
    let older = NSButton(title: "Older", target: nil, action: nil)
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
    var pendingSearch: DispatchWorkItem?
    var generation = 0
    var previousApp: NSRunningApplication?
    let images = NSCache<NSNumber, NSImage>()
    var pendingImages: Set<Int64> = []
    var keyMonitor: Any?
    let emptyLabel = NSTextField(labelWithString: "Copy something to start your history.")
    let optionsButton = NSButton()
    let optionsMenu = NSMenu()
    var previewPane: PreviewPane?
    var pendingPreview: DispatchWorkItem?
    var previewGeneration = 0
    var hoveredID: Int64?
    var shownPreviewID: Int64?
    let preview = CommandLine.arguments.contains("--preview")

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let base = ProcessInfo.processInfo.environment["CLIPKEEP_DATA_DIR"]
                ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Mnevo").path
            try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: base)
            storage = try Storage(path: base + "/history.sqlite")
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: base + "/history.sqlite")
            setupWindow()
            setupMenu()
            images.countLimit = 32
            images.totalCostLimit = 4 * 1024 * 1024
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.panel.isKeyWindow, self.resultsReady, event.modifierFlags.contains(.command),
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
            showHistory(nil)
        } catch { showFatal(error) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        pendingSearch?.cancel()
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        queue.sync { _ = try? storage?.json("checkpoint", as: [String: String].self) }
    }
    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Mnevo clipboard history")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(showHistory(_:))
        func action(_ title: String, _ selector: Selector, key: String = "") {
            let item = optionsMenu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            item.target = self
        }
        action("Newest Items", #selector(newestPage(_:)))
        action("Older Items", #selector(olderPage(_:)))
        action("Delete Selected", #selector(deleteSelected(_:)))
        action("Preview Selected (Space)", #selector(previewSelected(_:)))
        optionsMenu.addItem(.separator())
        action("Pause Recording", #selector(toggleRecording(_:)))
        action("Storage Info", #selector(storageInfo(_:)))
        action("About Mnevo", #selector(about(_:)))
        optionsMenu.addItem(.separator())
        let quit = optionsMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApplication.shared
    }
    @objc func openOptions(_ sender: NSButton) {
        optionsMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }
    @objc func about(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Mnevo"
        alert.informativeText = "Local clipboard history.\n⌘⇧V opens history. Return or ⌘1–9 copies an item, then ⌘V pastes.\nHold still for 2 seconds to preview, or press Space. Escape returns to history."
        alert.runModal()
    }
    @objc func clearHistory(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This removes all saved items from Mnevo."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        queue.async { [self] in
            do {
                _ = try storage.json("clear", as: [String: String].self)
                DispatchQueue.main.async {
                    self.images.removeAllObjects()
                    self.cursor = 0
                    self.reload()
                }
            } catch { DispatchQueue.main.async { self.message.stringValue = error.localizedDescription } }
        }
    }
    func setupHotkey() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<App>.fromOpaque(context).takeUnretainedValue()
            app.showHistory(nil)
            return noErr
        }
        let installed = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type, context, &eventHandler)
        guard installed == noErr else { message.stringValue = "Global shortcut unavailable. Open history from the menu bar."; return }
        let identifier = EventHotKeyID(signature: OSType(0x434C4950), id: 1)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey), identifier, GetApplicationEventTarget(), 0, &hotkey)
        if result != noErr { message.stringValue = "⌘⇧V is in use. Open history from the menu bar." }
    }
    func setupWindow() {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        panel = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: min(640, screenHeight - 60)), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        panel.title = preview ? "Mnevo Preview — Recording Off" : "Mnevo"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.minSize = NSSize(width: 420, height: 280)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = true
        panel.level = .floating
        panel.center()
        let surface = NSView()
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 12
        surface.layer?.masksToBounds = true
        panel.contentView = surface
        surface.layer?.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1).cgColor
        (panel as? HistoryPanel)?.onHide = { [weak self] in self?.closePreview() }
        panel.acceptsMouseMovedEvents = true
        panel.delegate = self
        let name = NSTextField(labelWithString: "Mnevo")
        name.font = .systemFont(ofSize: 14, weight: .semibold)
        name.textColor = .secondaryLabelColor
        name.setContentCompressionResistancePriority(.required, for: .horizontal)
        search.placeholderString = "Search…"
        search.font = .systemFont(ofSize: 14)
        search.focusRingType = .none
        search.delegate = self
        search.setAccessibilityLabel("Search clipboard history")
        optionsButton.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More options")
        optionsButton.isBordered = false
        optionsButton.target = self
        optionsButton.action = #selector(openOptions(_:))
        optionsButton.toolTip = "More options"
        let header = NSStackView(views: [name, search, optionsButton])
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
        table.copySelection = { [weak self] in self?.copySelected(nil) }
        table.deleteSelection = { [weak self] in self?.deleteSelected(nil) }
        table.hover = { [weak self] row in self?.hoverRow(row) }
        table.didScroll = { [weak self] in self?.closePreview() }
        table.previewSelection = { [weak self] in
            guard let self, self.rows.indices.contains(self.table.selectedRow) else { return }
            self.hoverRow(self.table.selectedRow, delay: 0, focus: true)
        }
        table.setAccessibilityLabel("Clipboard history entries")
        scroll.documentView = table
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        let separator = NSBox()
        separator.boxType = .separator
        let clear = NSButton(title: "Clear all", target: self, action: #selector(clearHistory(_:)))
        clear.isBordered = false
        clear.font = .systemFont(ofSize: 12)
        message.stringValue = "Return to copy · ⌘V to paste"
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 11)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        message.alignment = .right
        let footer = NSStackView(views: [clear, message])
        footer.orientation = .horizontal
        footer.spacing = 12
        for view in [header, scroll, separator, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
            header.topAnchor.constraint(equalTo: surface.topAnchor, constant: 10),
            header.heightAnchor.constraint(equalToConstant: 28),
            optionsButton.widthAnchor.constraint(equalToConstant: 24),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
            separator.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
            separator.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
            separator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -5),
            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -9),
            footer.heightAnchor.constraint(equalToConstant: 22),
        ])
    }
    @objc func showHistory(_ sender: Any?) {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        cursor = 0
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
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
                    case .success: if panel.isVisible && cursor == 0 { reload() }
                    case .failure(let error): message.stringValue = error.localizedDescription
                    }
                }
            }
        } catch { message.stringValue = error.localizedDescription }
    }
    func reload(immediate: Bool = false) {
        closePreview()
        pendingSearch?.cancel()
        generation += 1
        let version = generation, query = search.stringValue, before = cursor
        if renderedQuery != query || renderedCursor != before {
            resultsReady = false
            rows = []
            table.reloadData()
            emptyLabel.isHidden = false
            emptyLabel.stringValue = "Searching…"
            message.stringValue = "Searching…"
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let result = try self.storage.json("list", id: before, query: query, as: [Entry].self)
                DispatchQueue.main.async { [self] in
                    guard self.generation == version else { return }
                    self.rows = result
                    self.renderedQuery = query
                    self.renderedCursor = before
                    self.resultsReady = true
                    let contentHeight = self.rows.reduce(CGFloat(90)) { $0 + ($1.has_thumbnail ? 64 : 30) }
                    let maxHeight = min(640, (self.panel.screen?.visibleFrame.height ?? 800) - 60)
                    let height = min(maxHeight, max(220, contentHeight))
                    var frame = self.panel.frame
                    frame.origin.y += frame.height - height
                    frame.size.height = height
                    self.panel.setFrame(frame, display: true)
                    self.table.reloadData()
                    self.emptyLabel.isHidden = !self.rows.isEmpty
                    self.emptyLabel.stringValue = query.isEmpty ? "Copy something to start your history." : "No matching items."
                    if !self.rows.isEmpty { self.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
                    self.older.isEnabled = self.rows.count == 50
                    self.message.stringValue = self.preview ? "Preview · recording off" : "Return to copy · ⌘V to paste"
                    if self.copyAfterSearch {
                        self.copyAfterSearch = false
                        self.copySelected(nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == version else { return }
                    self.rows = []
                    self.resultsReady = false
                    self.copyAfterSearch = false
                    self.table.reloadData()
                    self.older.isEnabled = false
                    self.message.stringValue = error.localizedDescription
                }
            }
        }
        pendingSearch = work
        queue.asyncAfter(deadline: .now() + (immediate ? 0 : 0.12), execute: work)
    }
    func controlTextDidChange(_ notification: Notification) { copyAfterSearch = false; cursor = 0; reload() }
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
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { rows[row].has_thumbnail ? 64 : 30 }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SelectionRow() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = rows[row]
        let identifier = NSUserInterfaceItemIdentifier("clip")
        let cell = table.makeView(withIdentifier: identifier, owner: self) as? ClipCell ?? ClipCell()
        cell.identifier = identifier
        let cached = images.object(forKey: NSNumber(value: entry.id))
        cell.configure(entry, shortcut: row + 1, image: cached)
        if entry.has_thumbnail && cached == nil && !pendingImages.contains(entry.id) {
            pendingImages.insert(entry.id)
            let version = generation
            queue.async { [self] in
                let bytes = try? storage.data(entry.id, item: 0, kind: "local.clipkeep.thumbnail")
                DispatchQueue.main.async { [self] in
                    pendingImages.remove(entry.id)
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
    func hoverRow(_ row: Int?, delay: TimeInterval = 2, focus: Bool = false) {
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
                    pane.show(entry: entry, info: info, bytes: bytes, beside: self.panel)
                    if focus {
                        pane.makeKeyAndOrderFront(nil)
                        pane.makeFirstResponder(pane.text)
                    }
                }
            }
        }
        pendingPreview = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    @objc func previewSelected(_ sender: Any?) { hoverRow(table.selectedRow, delay: 0, focus: true) }
    @objc func newestPage(_ sender: Any?) { cursor = 0; reload() }
    @objc func olderPage(_ sender: Any?) { guard let last = rows.last else { return }; cursor = last.id; reload() }
    @objc func copySelected(_ sender: Any?) {
        guard !restoring else { return }
        guard resultsReady && renderedQuery == search.stringValue && renderedCursor == cursor else {
            copyAfterSearch = true
            reload(immediate: true)
            return
        }
        guard rows.indices.contains(table.selectedRow) else { return }
        let id = rows[table.selectedRow].id
        restoring = true
        message.stringValue = "Copying…"
        queue.async { [self] in
            let result = Result { try storage.load(id) }
            DispatchQueue.main.async { [self] in
                defer { restoring = false }
                do {
                    let formats = try result.get()
                    try restore(formats, to: clipboard)
                    lastCount = clipboard.changeCount
                    panel.orderOut(nil)
                    previousApp?.activate(options: [])
                } catch { message.stringValue = error.localizedDescription }
            }
        }
    }
    @objc func deleteSelected(_ sender: Any?) {
        guard rows.indices.contains(table.selectedRow) else { return }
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
    }
    @objc func storageInfo(_ sender: Any?) {
        queue.async { [self] in
            do {
                let stats = try storage.json("stats", as: Statistics.self)
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Local clipboard storage"
                    let raw = ByteCountFormatter.string(fromByteCount: stats.raw_bytes, countStyle: .file)
                    let stored = ByteCountFormatter.string(fromByteCount: stats.stored_bytes, countStyle: .file)
                    alert.informativeText = "\(stats.count) items\nPayloads: \(raw) → \(stored)\nDatabase and search index use additional disk space.\nFile references point to originals; files are not backed up."
                    alert.runModal()
                }
            } catch { DispatchQueue.main.async { self.message.stringValue = error.localizedDescription } }
        }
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
            do { try runNativeTests(); try runStorageTests(); try runWindowTests(); try runControllerTests(); try runDwellTests() }
            catch { fputs("FAIL: \(error.localizedDescription)\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = App()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
