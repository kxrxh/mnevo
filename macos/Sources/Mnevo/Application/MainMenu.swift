import AppKit

extension AppDelegate {
    func installMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Mnevo")
        let aboutItem = appMenu.addItem(
            withTitle: "About Mnevo", action: #selector(about(_:)), keyEquivalent: "")
        aboutItem.target = self
        let updatesItem = appMenu.addItem(
            withTitle: "Check for Updates…", action: #selector(checkForUpdates(_:)),
            keyEquivalent: "")
        updatesItem.target = self
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(
            withTitle: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        let quitItem = appMenu.addItem(
            withTitle: "Quit Mnevo", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        quitItem.target = NSApplication.shared
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(
            withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(
            withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        let closeItem = windowMenu.addItem(
            withTitle: "Close Window", action: #selector(closeFrontWindow(_:)), keyEquivalent: "w")
        closeItem.target = self
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let guideItem = helpMenu.addItem(
            withTitle: "Mnevo Quick Guide", action: #selector(openGuide(_:)), keyEquivalent: "")
        guideItem.target = self
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)

        NSApplication.shared.windowsMenu = windowMenu
        NSApplication.shared.helpMenu = helpMenu
        NSApplication.shared.mainMenu = mainMenu
    }

    // MARK: - Window focus

    @objc func closeFrontWindow(_ sender: Any?) {
        guard NSApplication.shared.modalWindow == nil, let window = NSApplication.shared.keyWindow
        else { return }
        if window === snippetEditor?.window {
            snippetEditor?.cancel(nil)
        } else if window === previewPane {
            closePreview()
            panel?.makeKeyAndOrderFront(nil)
        } else if window === panel {
            panel.orderOut(nil)
        } else {
            window.performClose(sender)
        }
    }

    func focusModalWindow() -> Bool {
        guard let modal = snippetEditor?.window ?? NSApplication.shared.modalWindow else {
            return false
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        modal.makeKeyAndOrderFront(nil)
        return true
    }
}
