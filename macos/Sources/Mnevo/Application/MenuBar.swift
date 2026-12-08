import AppKit

extension AppDelegate: NSMenuItemValidation {
    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "clipboard", accessibilityDescription: "Mnevo clipboard history")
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
            let quit = menu.addItem(
                withTitle: "Quit", action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q")
            quit.target = NSApplication.shared
        }
        statusItem.isVisible = settings.showMenuBarIcon
    }

    @objc func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApplication.shared.currentEvent
        if event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        {
            panel?.orderOut(nil)
            statusMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
        } else {
            showHistory(nil)
        }
    }

    @objc func openOptions(_ sender: NSButton) {
        optionsMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleRecording(_:)) {
            menuItem.title = recording ? "Pause Recording" : "Resume Recording"
            return !preview
        }
        if menuItem.action == #selector(clearHistory(_:)) {
            return !storageOperationPending && !restoring && !knownEmptyHistory
        }
        if menuItem.action == #selector(deleteSelected(_:))
            || menuItem.action == #selector(previewSelected(_:))
        {
            return canUseSelection
        }
        if menuItem.action == #selector(olderPage(_:)) {
            return resultsReady && hasMore && !storageOperationPending
        }
        if menuItem.action == #selector(newestPage(_:)) {
            return resultsReady && cursor > 0 && !storageOperationPending
        }
        if menuItem.action == #selector(closeFrontWindow(_:)) {
            return NSApplication.shared.keyWindow != nil && NSApplication.shared.modalWindow == nil
        }
        return true
    }
}
