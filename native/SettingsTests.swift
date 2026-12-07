import AppKit

private struct SettingsTestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
private func settingsCheck(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw SettingsTestFailure(message: message) }
}

func runSettingsTests() throws {
    let suite = "mnevo.settings.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { throw SettingsTestFailure(message: "Cannot create isolated defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }
    var chosen = AppSettings()
    chosen.openShortcut = KeyboardShortcut(keyCode: 0, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
    chosen.previewShortcut = nil
    chosen.theme = .light
    chosen.surface = .frosted
    chosen.accentHex = "#ABCDEF"
    chosen.opacity = 0.8
    chosen.hoverDelay = 3
    let store = SettingsStore(defaults: defaults)
    store.save(chosen)
    let loaded = SettingsStore(defaults: defaults).value
    try settingsCheck(loaded == chosen, "Settings should survive reopening the store, including disabled shortcuts")

    defaults.set(Data("{\"showMenuBarIcon\":false,\"openHistoryOnLaunch\":false}".utf8), forKey: SettingsStore.storageKey)
    let startup = SettingsStore(defaults: defaults).value
    store.save(startup)
    let encodedStartup = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SettingsStore(defaults: defaults).value)) as? [String: Any]
    try settingsCheck(encodedStartup?["showMenuBarIcon"] as? Bool == false && encodedStartup?["openHistoryOnLaunch"] as? Bool == false,
                      "Hidden menu-bar and quiet-launch choices must survive reopening the settings store")

    defaults.set(Data("not JSON".utf8), forKey: SettingsStore.storageKey)
    try settingsCheck(SettingsStore(defaults: defaults).value == AppSettings(), "Corrupt settings must recover to defaults")
    defaults.set(Data("{\"theme\":\"light\",\"fontSize\":\"broken\",\"hoverDelay\":4}".utf8), forKey: SettingsStore.storageKey)
    let partial = SettingsStore(defaults: defaults).value
    try settingsCheck(partial.theme == .light && partial.hoverDelay == 4 && partial.fontSize == 14, "One invalid or missing field must not discard other stored choices")
    try settingsCheck(partial.showMenuBarIcon && partial.openHistoryOnLaunch, "Older settings must preserve visible-icon and open-on-launch behavior")

    var limits = AppSettings()
    limits.opacity = -1; limits.cornerRadius = 300; limits.popupWidth = 10; limits.fontSize = 90; limits.hoverDelay = .infinity
    limits.backgroundHex = "bad"; limits.accentHex = "#00ff99"
    let valid = limits.normalized()
    try settingsCheck(valid.opacity == 0.65 && valid.cornerRadius == 24 && valid.popupWidth == 420 && valid.fontSize == 18 && valid.hoverDelay == 2, "Settings must clamp unsafe appearance and delay values")
    try settingsCheck(valid.backgroundHex == "#292929" && valid.accentHex == "#00FF99", "Color input must be validated and normalized")

    var shortcuts = AppSettings()
    shortcuts.previewShortcut = shortcuts.deleteShortcut
    try settingsCheck(shortcuts.validationError() != nil, "Duplicate shortcut actions must be rejected")
    shortcuts = AppSettings()
    shortcuts.openShortcut = KeyboardShortcut(keyCode: 0, modifiers: 0)
    try settingsCheck(shortcuts.validationError() != nil, "Global typing keys require a modifier")
    shortcuts.openShortcut = KeyboardShortcut(keyCode: 0, modifiers: NSEvent.ModifierFlags.shift.rawValue)
    try settingsCheck(shortcuts.validationError() != nil, "Shift-only global typing shortcuts must be rejected")
    shortcuts = AppSettings()
    shortcuts.previewShortcut = KeyboardShortcut(keyCode: 53, modifiers: 0)
    try settingsCheck(shortcuts.validationError() != nil, "Escape must stay available to dismiss windows")
    shortcuts.previewShortcut = KeyboardShortcut(keyCode: 18, modifiers: NSEvent.ModifierFlags.command.rawValue)
    try settingsCheck(shortcuts.validationError() != nil, "Command-number shortcuts must remain reserved for items")
    try settingsCheck(AppSettings().validationError() == nil, "Default shortcuts must be valid")

    let modified = KeyboardShortcut(keyCode: 35, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue)
    guard let match = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option, .capsLock], timestamp: 0, windowNumber: 0, context: nil, characters: "p", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35),
          let extra = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option, .shift], timestamp: 0, windowNumber: 0, context: nil, characters: "P", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35) else { throw SettingsTestFailure(message: "Cannot create key event fixture") }
    try settingsCheck(modified.matches(match) && !modified.matches(extra), "Shortcut matching must ignore Caps Lock and require exact shortcut modifiers")
    print("PASS: settings persistence, corrupt/partial recovery, bounds, shortcut conflicts and modifier matching")
}

func runSettingsWindowTests() throws {
    _ = NSApplication.shared
    var attempted: AppSettings?
    let controller = SettingsWindowController(settings: AppSettings()) { candidate in
        attempted = candidate
        return "Cannot register this shortcut."
    }
    func find(_ identifier: String, in view: NSView) -> NSView? {
        if view.identifier?.rawValue == identifier { return view }
        return view.subviews.lazy.compactMap { find(identifier, in: $0) }.first
    }
    guard let content = controller.window?.contentView,
          let hover = find("hoverPreview", in: content) as? NSButton else { throw SettingsTestFailure(message: "Settings window must expose a hover preview control") }
    guard let icon = find("showMenuBarIcon", in: content) as? NSButton,
          let startup = find("openHistoryOnLaunch", in: content) as? NSButton else {
        throw SettingsTestFailure(message: "Settings window must expose menu-bar and startup controls")
    }
    icon.performClick(nil)
    try settingsCheck(attempted?.showMenuBarIcon == false && icon.state == .on,
                      "A rejected menu-bar change must send the candidate and restore its saved checkbox state")
    startup.performClick(nil)
    try settingsCheck(attempted?.openHistoryOnLaunch == false && startup.state == .on,
                      "A rejected startup change must send the candidate and restore its saved checkbox state")
    hover.performClick(nil)
    try settingsCheck(attempted?.hoverPreview == false, "Changing a settings control must send the actual candidate")
    try settingsCheck(hover.state == .on, "A rejected change must restore the previously saved value")
    guard let error = find("settingsError", in: content) as? NSTextField else { throw SettingsTestFailure(message: "Settings must display rejected changes") }
    try settingsCheck(!error.isHidden && !error.stringValue.isEmpty, "A rejected change must show a visible error")
    guard let login = find("launchAtLogin", in: content) as? NSButton,
          let loginSettings = find("loginItemsSettings", in: content) as? NSButton,
          let status = find("loginItemStatus", in: content) as? NSTextField else {
        throw SettingsTestFailure(message: "Settings must expose system-managed login controls")
    }
    try settingsCheck(!login.isEnabled && !loginSettings.isEnabled, "Login controls must wait for actual system state")
    var loginAttempt: Bool?
    var loginChanges = 0
    controller.onLaunchAtLoginChange = { enabled in loginAttempt = enabled; loginChanges += 1; return "System rejected this login item." }
    controller.updateLaunchAtLogin(enabled: false, note: "Not registered")
    login.performClick(nil)
    try settingsCheck(loginAttempt == true && login.state == .off, "A failed login registration must restore actual system state; requested=\(String(describing: loginAttempt)), state=\(login.state.rawValue)")
    try settingsCheck(error.stringValue == "System rejected this login item.", "Login registration errors must be shown inline")
    controller.onLaunchAtLoginChange = { [weak controller] _ in
        loginChanges += 1
        controller?.updateLaunchAtLogin(enabled: true, note: "Approval required", needsApproval: true)
        return nil
    }
    login.performClick(nil)
    try settingsCheck(login.state == .mixed && status.stringValue == "Approval required" && !status.isHidden,
                      "A successful callback must preserve a synchronous pending-approval state")
    try settingsCheck(error.isHidden, "A successful login update must clear the previous error")
    var loginSettingsOpened = false
    controller.onOpenLoginItemsSettings = { loginSettingsOpened = true }
    controller.updateLaunchAtLogin(enabled: true, note: "Approval required", needsApproval: true)
    loginSettings.performClick(nil)
    try settingsCheck(loginSettingsOpened, "Login Items Settings must invoke its supplied action")
    var becameKey = false
    controller.onWindowBecameKey = { becameKey = true }
    controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    try settingsCheck(becameKey, "Returning to Settings must request fresh system state")
    func resetButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == "Reset Defaults" { return button }
        return view.subviews.lazy.compactMap { resetButton(in: $0) }.first
    }
    guard let reset = resetButton(in: content) else {
        throw SettingsTestFailure(message: "Settings must expose Reset Defaults")
    }
    let changesBeforeReset = loginChanges
    reset.performClick(nil)
    try settingsCheck(loginChanges == changesBeforeReset && login.state == .mixed, "Reset Defaults must not alter the macOS login item")
    controller.window?.close()
    try runSettingsLayoutTests()
    print("PASS: native settings controls apply candidates and visibly revert rejected changes")
}

func runShortcutRecorderTests() throws {
    _ = NSApplication.shared
    var changes: [AppSettings] = []
    var recording: [Bool] = []
    let controller = SettingsWindowController(settings: AppSettings()) { candidate in changes.append(candidate); return nil }
    controller.onRecordingChanged = { recording.append($0) }
    func find(_ view: NSView) -> NSButton? {
        if view.identifier?.rawValue == "shortcutRecorder.Open history", let button = view as? NSButton { return button }
        return view.subviews.lazy.compactMap(find).first
    }
    guard let content = controller.window?.contentView, let recorder = find(content) else { throw SettingsTestFailure(message: "Missing shortcut recorder") }
    func event(_ key: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        guard let value = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key) else { throw SettingsTestFailure(message: "Cannot create recorder event") }
        return value
    }
    recorder.performClick(nil)
    try settingsCheck(recording == [true], "Recording must suspend the app hotkey exactly once")
    recorder.keyDown(with: try event(46, flags: [.command, .option]))
    try settingsCheck(changes.last?.openShortcut == KeyboardShortcut(keyCode: 46, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue), "Recorder must apply the pressed key and modifiers")
    try settingsCheck(recording == [true, false], "Committing a shortcut must finish recording")
    recorder.performClick(nil)
    recorder.keyDown(with: try event(53))
    try settingsCheck(changes.count == 1 && recording.last == false, "Escape must cancel without changing the shortcut")
    recorder.performClick(nil)
    recorder.keyDown(with: try event(48))
    try settingsCheck(changes.count == 1 && recording.last == false, "Tab must leave the recorder without changing the shortcut")
    recorder.performClick(nil)
    controller.window?.close()
    try settingsCheck(recording.last == false, "Closing Settings must resume normal shortcut handling")
    print("PASS: shortcut recorder commits exact keys, cancels with Escape/Tab and finishes on window close")
}

private func runSettingsLayoutTests() throws {
    let controller = SettingsWindowController(settings: AppSettings()) { _ in nil }
    guard let window = controller.window, let tabs = window.contentViewController as? NSTabViewController else {
        throw SettingsTestFailure(message: "Settings tabs are unavailable")
    }
    window.setContentSize(NSSize(width: 620, height: 820))
    for index in tabs.tabViewItems.indices {
        tabs.selectedTabViewItemIndex = index
        guard let page = tabs.tabViewItems[index].viewController?.view else { throw SettingsTestFailure(message: "Settings page is unavailable") }
        window.contentView?.layoutSubtreeIfNeeded()
        page.layoutSubtreeIfNeeded()
        guard let scroll = page.subviews.compactMap({ $0 as? NSScrollView }).first,
              let document = scroll.documentView,
              let stack = document.subviews.compactMap({ $0 as? NSStackView }).first,
              let reset = page.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Reset Defaults" }) else {
            throw SettingsTestFailure(message: "Settings layout is incomplete")
        }
        let clip = scroll.contentView
        let viewportTop = clip.convert(NSPoint(x: clip.bounds.midX, y: clip.isFlipped ? clip.bounds.minY : clip.bounds.maxY), to: page)
        let contentTop = stack.convert(NSPoint(x: stack.bounds.midX, y: stack.isFlipped ? stack.bounds.minY : stack.bounds.maxY), to: page)
        let gap = abs(viewportTop.y - contentTop.y)
        try settingsCheck(abs(gap - 24) <= 1, "\(tabs.tabViewItems[index].label) content must start 24 pt below the viewport top; found \(gap) pt")
        try settingsCheck(document.frame.height >= clip.bounds.height - 1, "Short settings pages must fill the viewport")
        try settingsCheck(reset.frame.width <= reset.intrinsicContentSize.width + 1, "Reset Defaults must keep its compact intrinsic width")
    }
    window.close()
    print("PASS: short settings tabs stay top-aligned in tall windows and Reset Defaults remains compact")
}
