import AppKit

func runStorageControllerTests() throws {
    let controller = App()
    controller.storage = try Storage(path: ":memory:")
    controller.setupWindow()
    defer { controller.settingsWindow?.close(); controller.panel.close() }
    controller.storageInfo(nil)
    guard controller.settingsWindow?.isStorageTabSelected == true else { throw ClipError(message: "Storage Info did not open the Storage tab") }
    controller.applyHistoryLimit(2)
    var appearance = controller.settings
    appearance.fontSize = 17
    _ = controller.applySettings(appearance)
    func waitForStorage() -> Bool {
        let deadline = Date().addingTimeInterval(1)
        while controller.storageOperationPending && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return !controller.storageOperationPending
    }
    guard waitForStorage(), controller.settings.historyLimit == 2, controller.settings.fontSize == 17 else {
        throw ClipError(message: "Async storage policy did not save or overwrote newer appearance settings")
    }
    try controller.queue.sync {
        for index in 0..<3 {
            let text = "Storage controller entry \(index)"
            try controller.storage.save(Capture(title: text, kind: "Text", formats: [ClipFormat(item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))]))
        }
        guard try controller.storage.usage().count == 2 else { throw ClipError(message: "Controller policy was not enforced by capture storage") }
    }
    controller.compactStorage()
    guard waitForStorage() else { throw ClipError(message: "Async compaction did not complete") }
    var unlimited = controller.settings
    unlimited.historyLimit = 0
    _ = controller.applySettings(unlimited)
    guard controller.queue.sync(execute: { controller.storage.historyLimit }) == 0 else {
        throw ClipError(message: "Resetting retention to Unlimited did not update the storage queue")
    }
    print("PASS: Storage Info opens its tab, async limits preserve other settings, captures enforce limits and Unlimited resets the policy")
}

func runPointerPopupTests() throws {
    guard let screen = NSScreen.main else { throw ClipError(message: "Pointer placement requires a screen") }
    let visible = screen.visibleFrame
    let point = NSPoint(x: visible.minX + 40, y: visible.minY + 220)
    let controller = App()
    controller.storage = try Storage(path: ":memory:")
    controller.setupWindow()
    defer { controller.panel.close() }
    func waitForRows(_ count: Int) -> Bool {
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            if controller.resultsReady && controller.rows.count == count { return true }
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return false
    }
    controller.showHistory(at: point)
    guard waitForRows(0) else { throw ClipError(message: "Pointer-positioned history did not load") }
    guard abs(controller.panel.frame.minX - point.x) <= 1 && abs(controller.panel.frame.maxY - point.y) <= 1 else {
        throw ClipError(message: "The first history result moved the popup away from its requested pointer position: \(controller.panel.frame)")
    }
    for index in 0..<30 {
        let text = "Pointer placement entry \(index)"
        try controller.storage.save(Capture(title: text, kind: "Text", formats: [ClipFormat(item: 0, kind: "public.utf8-plain-text", data: Data(text.utf8))]))
    }
    controller.reload(immediate: true)
    guard waitForRows(30) else { throw ClipError(message: "Growing history did not load") }
    guard visible.insetBy(dx: 7, dy: 7).contains(controller.panel.frame) else {
        throw ClipError(message: "History growth moved the pointer popup outside the visible screen: \(controller.panel.frame)")
    }
    print("PASS: shortcut placement survives initial async sizing and growing history stays on screen")
}

func runStartupSettingsTests() throws {
    let controller = App()
    controller.setupWindow()
    controller.setupMenu()
    defer {
        controller.settingsWindow?.close()
        controller.panel.close()
        NSStatusBar.system.removeStatusItem(controller.statusItem)
    }
    let candidate = try JSONDecoder().decode(AppSettings.self, from: Data("{\"showMenuBarIcon\":false,\"openShortcut\":null}".utf8))
    guard controller.applySettings(candidate) == nil else { throw ClipError(message: "Hidden menu-bar settings were rejected") }
    var failures: [String] = []
    if controller.statusItem.isVisible { failures.append("Menu-bar visibility did not apply to the running status item") }
    let delegate: NSApplicationDelegate = controller
    let result = delegate.applicationShouldHandleReopen?(NSApplication.shared, hasVisibleWindows: false)
    if result != false || controller.settingsWindow?.window?.isVisible != true {
        failures.append("Reopening Mnevo without its icon or hotkey did not open Settings")
    }
    let restored = try JSONDecoder().decode(AppSettings.self, from: Data("{\"showMenuBarIcon\":true,\"openShortcut\":null}".utf8))
    _ = controller.applySettings(restored)
    if !controller.statusItem.isVisible { failures.append("Re-enabling the menu-bar icon did not restore it") }
    if !failures.isEmpty { throw ClipError(message: failures.joined(separator: "; ")) }
    print("PASS: menu-bar visibility changes live and reopening without an icon or hotkey opens Settings")
}

func runSearchEditingTests() throws {
    let controller = App()
    controller.setupWindow()
    let previousMenu = NSApplication.shared.mainMenu
    defer { controller.panel.close(); NSApplication.shared.mainMenu = previousMenu }
    controller.installMainMenu()
    controller.panel.makeKeyAndOrderFront(nil)
    controller.search.stringValue = "Search with several words"
    controller.panel.makeFirstResponder(controller.search)
    controller.search.selectText(nil)
    guard let editor = controller.search.currentEditor() as? NSTextView else {
        throw ClipError(message: "Search field editor did not acquire focus")
    }
    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                windowNumber: controller.panel.windowNumber, context: nil, characters: "a",
                                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
    guard let item = NSApplication.shared.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: {
        $0.keyEquivalent == "a" && $0.keyEquivalentModifierMask == .command
    }), item.target == nil else {
        throw ClipError(message: "Command-A is missing its standard responder-chain menu command")
    }
    // Command-launched tests may have no key window, so provide the real field editor as the receiver.
    item.target = editor
    defer { item.target = nil }
    let handled = NSApplication.shared.mainMenu?.performKeyEquivalent(with: event) == true
    guard handled && editor.selectedRange() == NSRange(location: 0, length: editor.string.utf16.count) else {
        throw ClipError(message: "Command-A did not select all search text through the application menu")
    }
    print("PASS: native Command-A menu command selects all search text with a real field-editor receiver")
}

func runAppSettingsTests() throws {
    let controller = App()
    controller.setupWindow()
    defer { controller.panel.close(); controller.releaseHotkeys() }
    var value = AppSettings()
    value.openShortcut = nil
    value.previewShortcut = KeyboardShortcut(keyCode: 49, modifiers: NSEvent.ModifierFlags.control.rawValue)
    value.deleteShortcut = KeyboardShortcut(keyCode: 51, modifiers: NSEvent.ModifierFlags.control.rawValue)
    value.theme = .light
    value.popupWidth = 640
    value.fontSize = 18
    value.showThumbnails = false
    guard controller.applySettings(value) == nil else { throw ClipError(message: "Settings update unexpectedly rejected") }
    guard controller.settings == value, controller.panel.frame.width == 640, controller.panel.appearance?.name == .aqua else {
        throw ClipError(message: "Settings did not apply to the live popup")
    }
    controller.rows = [Entry(id: 1, title: "Image", kind: "Image", raw_bytes: 1, stored_bytes: 1, has_thumbnail: true)]
    precondition(controller.tableView(controller.table, heightOfRow: 0) == 30)
    func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                        windowNumber: controller.panel.windowNumber, context: nil,
                        characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: code)!
    }
    controller.rows = []
    precondition(controller.handleLocalShortcut(key(49, .control)))
    precondition(!controller.handleLocalShortcut(key(49, [])))
    precondition(controller.handleLocalShortcut(key(51, .control)))
    value.deleteShortcut = KeyboardShortcut(keyCode: 9, modifiers: NSEvent.ModifierFlags.command.rawValue)
    _ = controller.applySettings(value)
    controller.panel.makeFirstResponder(controller.search)
    controller.search.selectText(nil)
    guard (controller.panel.firstResponder as? NSTextView)?.isFieldEditor == true else { throw ClipError(message: "Search field editor did not acquire focus") }
    guard !controller.handleLocalShortcut(key(9, .command)) else { throw ClipError(message: "Delete shortcut consumed native Paste while editing search") }
    controller.emptyLabel.textColor = .magenta
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    guard controller.emptyLabel.textColor?.mnevoHexString == controller.settings.secondaryTextColor.mnevoHexString else {
        throw ClipError(message: "Accessibility display changes did not refresh cached content colors")
    }
    print("PASS: live settings update theme, width, thumbnails, accessibility colors and shortcuts without stealing search editing")

    let first = App(), second = App()
    defer { first.releaseHotkeys(); second.releaseHotkeys() }
    var a = AppSettings(), b = AppSettings()
    let flags = NSEvent.ModifierFlags([.command, .control, .option, .shift]).rawValue
    a.openShortcut = KeyboardShortcut(keyCode: 80, modifiers: flags)
    b.openShortcut = KeyboardShortcut(keyCode: 90, modifiers: flags)
    guard first.applySettings(a) == nil, first.hotkey != nil else { throw ClipError(message: "Could not register isolated F19 test shortcut") }
    guard second.applySettings(b) == nil, second.hotkey != nil else { throw ClipError(message: "Could not register isolated F20 test shortcut") }
    let previous = first.hotkey
    guard first.applySettings(b) != nil, first.settings == a, first.hotkey == previous else {
        throw ClipError(message: "Conflicting global shortcut did not retain the original binding")
    }
    print("PASS: real global shortcut collision retains previous settings and registered binding")
}
