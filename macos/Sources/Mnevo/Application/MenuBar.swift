import AppKit

extension AppDelegate: NSMenuItemValidation {
    // MARK: - Status item

    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "clipboard", accessibilityDescription: "Mnevo clipboard history")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.toolTip = "Mnevo — click for history, right-click for options"

        addAction(statusMenu, "Open History", "clipboard", #selector(showHistory(_:)))
        statusMenu.addItem(.separator())
        addHistoryControls(to: statusMenu)
        addAction(statusMenu, "Clear History…", "trash", #selector(clearHistory(_:)))
        statusMenu.addItem(.separator())
        addHelpActions(to: statusMenu)
        addQuit(to: statusMenu)
        statusItem.isVisible = settings.showMenuBarIcon
    }

    // MARK: - History menus

    func makeOptionsMenu() -> NSMenu {
        let menu = NSMenu(title: "More Options")
        if let entry = entryForAction(nil) {
            addSelectionActions(to: menu, entry: entry)
            menu.addItem(.separator())
        }

        if newest.isEnabled || older.isEnabled {
            if newest.isEnabled {
                addAction(menu, "Show Newest Items", "arrow.up.to.line", #selector(newestPage(_:)))
            }
            if older.isEnabled {
                addAction(menu, "Show Older Items", "arrow.down", #selector(olderPage(_:)))
            }
            menu.addItem(.separator())
        }

        addHistoryControls(to: menu)
        let help = NSMenu(title: "Help & Updates")
        addHelpActions(to: help)
        addAction(menu, help.title, "questionmark.circle", nil).submenu = help
        addQuit(to: menu)
        return menu
    }

    func selectionMenu() -> NSMenu {
        let menu = NSMenu()
        if let entry = entryForAction(nil) {
            addSelectionActions(to: menu, entry: entry)
        }
        return menu
    }

    private func addSelectionActions(to menu: NSMenu, entry: HistoryEntry) {
        // Keep the original target even if a clipboard refresh moves the selection.
        let pin = addAction(
            menu, entry.pinned ? "Unpin" : "Pin to Top", entry.pinned ? "pin.slash" : "pin",
            #selector(togglePinSelected(_:)))
        pin.representedObject = entry
        let name = addAction(
            menu, entry.customTitle == nil ? "Name Snippet…" : "Rename Snippet…", "pencil",
            #selector(renameSelected(_:)))
        name.representedObject = entry
        let delete = addAction(menu, "Delete Item", "trash", #selector(deleteSelected(_:)))
        delete.representedObject = entry
    }

    private func addHistoryControls(to menu: NSMenu) {
        addAction(menu, "Pause Recording", "pause.circle", #selector(toggleRecording(_:)))
        addAction(menu, "Manage Storage…", "internaldrive", #selector(storageInfo(_:)))
        addAction(menu, "Settings…", "gearshape", #selector(openSettings(_:)), key: ",")
    }

    private func addHelpActions(to menu: NSMenu) {
        addAction(menu, "Quick Guide", "book", #selector(openGuide(_:)))
        addAction(
            menu, "Check for Updates…", "arrow.triangle.2.circlepath",
            #selector(checkForUpdates(_:)))
        addAction(menu, "About Mnevo", "info.circle", #selector(about(_:)))
    }

    private func addQuit(to menu: NSMenu) {
        menu.addItem(.separator())
        addAction(menu, "Quit Mnevo", "power", #selector(NSApplication.terminate(_:)), key: "q")
            .target = NSApplication.shared
    }

    @discardableResult
    private func addAction(
        _ menu: NSMenu, _ title: String, _ symbol: String, _ action: Selector?, key: String = ""
    ) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if #available(macOS 27, *) {
            #if compiler(>=6.4)
                item.preferredImageVisibility = .visible
            #else
                // Release builds using the macOS 26 SDK still run on macOS 27.
                item.setValue(1, forKey: "preferredImageVisibility")
            #endif
        }
        return item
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
        closePreview()
        let menu = makeOptionsMenu()
        menu.update()
        let rtl = sender.userInterfaceLayoutDirection == .rightToLeft
        let x = rtl ? sender.bounds.minX + menu.size.width : sender.bounds.maxX - menu.size.width
        let y = sender.isFlipped ? sender.bounds.maxY + 14 : sender.bounds.minY - 14
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: sender)
    }

    // MARK: - Available actions

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates(_:)) { return !preview }
        if menuItem.action == #selector(togglePinSelected(_:))
            || menuItem.action == #selector(renameSelected(_:))
            || menuItem.action == #selector(deleteSelected(_:))
        {
            return entryForAction(menuItem) != nil
        }
        if menuItem.action == #selector(toggleRecording(_:)) {
            menuItem.title = recording ? "Pause Recording" : "Resume Recording"
            menuItem.image = NSImage(
                systemSymbolName: recording ? "pause.circle" : "play.circle",
                accessibilityDescription: nil)
            return !preview
        }
        if menuItem.action == #selector(clearHistory(_:)) {
            return !storageOperationPending && !restoring && !knownEmptyHistory
        }
        if menuItem.action == #selector(olderPage(_:)) { return older.isEnabled }
        if menuItem.action == #selector(newestPage(_:)) { return newest.isEnabled }
        if menuItem.action == #selector(closeFrontWindow(_:)) {
            return NSApplication.shared.keyWindow != nil && NSApplication.shared.modalWindow == nil
        }
        return true
    }
}
