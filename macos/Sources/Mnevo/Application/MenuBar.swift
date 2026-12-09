import AppKit

extension AppDelegate: NSMenuItemValidation, NSMenuDelegate {
    // MARK: - Menu construction

    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "clipboard", accessibilityDescription: "Mnevo clipboard history")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.toolTip = "Mnevo — click for history, right-click for options"

        func addAction(_ menu: NSMenu, _ title: String, _ selector: Selector, key: String = "") {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
            item.target = self
        }

        addAction(optionsMenu, "Settings…", #selector(openSettings(_:)), key: ",")
        optionsMenu.addItem(.separator())
        addAction(optionsMenu, "Newest Items", #selector(newestPage(_:)))
        addAction(optionsMenu, "Older Items", #selector(olderPage(_:)))
        addSnippetActions(to: optionsMenu)
        addAction(optionsMenu, "Delete Selected", #selector(deleteSelected(_:)))
        addAction(optionsMenu, "Preview Selected", #selector(previewSelected(_:)))
        optionsMenu.addItem(.separator())
        addAction(optionsMenu, "Pause Recording", #selector(toggleRecording(_:)))
        addAction(optionsMenu, "Storage Info", #selector(storageInfo(_:)))
        addAction(optionsMenu, "Quick Guide…", #selector(openGuide(_:)))
        addAction(optionsMenu, "Check for Updates…", #selector(checkForUpdates(_:)))
        addAction(optionsMenu, "About Mnevo", #selector(about(_:)))
        optionsMenu.delegate = self

        addAction(statusMenu, "Open History", #selector(showHistory(_:)))
        statusMenu.addItem(.separator())
        addAction(statusMenu, "Settings…", #selector(openSettings(_:)), key: ",")
        addAction(statusMenu, "Pause Recording", #selector(toggleRecording(_:)))
        addAction(statusMenu, "Storage Info", #selector(storageInfo(_:)))
        addAction(statusMenu, "Clear History…", #selector(clearHistory(_:)))
        statusMenu.addItem(.separator())
        addAction(statusMenu, "Quick Guide…", #selector(openGuide(_:)))
        addAction(statusMenu, "Check for Updates…", #selector(checkForUpdates(_:)))
        addAction(statusMenu, "About Mnevo", #selector(about(_:)))

        for menu in [optionsMenu, statusMenu] {
            menu.addItem(.separator())
            let quit = menu.addItem(
                withTitle: "Quit", action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q")
            quit.target = NSApplication.shared
        }
        statusItem.isVisible = settings.showMenuBarIcon
    }

    // MARK: - Menu presentation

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

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === optionsMenu else { return }
        let entry = entryForAction(nil)
        let selectionActions: Set<Selector> = [
            #selector(togglePinSelected(_:)), #selector(renameSelected(_:)),
            #selector(deleteSelected(_:)), #selector(previewSelected(_:)),
        ]
        for item in menu.items {
            guard let action = item.action, selectionActions.contains(action) else { continue }
            // Preserve an empty selection too; a refresh must not give this menu a new target.
            item.representedObject = entry.map { $0 as Any } ?? NSNull()
        }
        menu.update()
    }

    // MARK: - Available actions

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates(_:)) { return !preview }
        if menuItem.action == #selector(togglePinSelected(_:)) {
            guard let entry = entryForAction(menuItem) else { return false }
            menuItem.title = entry.pinned ? "Unpin" : "Pin to Top"
            return true
        }
        if menuItem.action == #selector(renameSelected(_:)) {
            guard let entry = entryForAction(menuItem) else { return false }
            menuItem.title = entry.customTitle == nil ? "Name Snippet…" : "Rename Snippet…"
            return true
        }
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
            return entryForAction(menuItem) != nil
        }
        if menuItem.action == #selector(olderPage(_:)) {
            return resultsReady && hasMore && !storageOperationPending
        }
        if menuItem.action == #selector(newestPage(_:)) {
            return resultsReady && cursor != nil && !storageOperationPending
        }
        if menuItem.action == #selector(closeFrontWindow(_:)) {
            return NSApplication.shared.keyWindow != nil && NSApplication.shared.modalWindow == nil
        }
        return true
    }
}
