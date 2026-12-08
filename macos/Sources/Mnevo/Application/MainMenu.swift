import AppKit

extension AppDelegate {
    func installMainMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Mnevo")
        let about = appMenu.addItem(
            withTitle: "About Mnevo", action: #selector(about(_:)), keyEquivalent: "")
        about.target = self
        appMenu.addItem(.separator())
        let settingsItem = appMenu.addItem(
            withTitle: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(
            withTitle: "Quit Mnevo", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        quit.target = NSApplication.shared
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(
            withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(
            withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        menu.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        let close = windowMenu.addItem(
            withTitle: "Close Window", action: #selector(closeFrontWindow(_:)), keyEquivalent: "w")
        close.target = self
        windowItem.submenu = windowMenu
        menu.addItem(windowItem)
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let guide = helpMenu.addItem(
            withTitle: "Mnevo Quick Guide", action: #selector(openGuide(_:)), keyEquivalent: "")
        guide.target = self
        helpItem.submenu = helpMenu
        menu.addItem(helpItem)
        NSApplication.shared.windowsMenu = windowMenu
        NSApplication.shared.helpMenu = helpMenu
        NSApplication.shared.mainMenu = menu
    }

    @objc func closeFrontWindow(_ sender: Any?) {
        guard NSApplication.shared.modalWindow == nil, let window = NSApplication.shared.keyWindow
        else { return }
        if window === previewPane {
            closePreview()
            panel?.makeKeyAndOrderFront(nil)
        } else if window === panel {
            panel.orderOut(nil)
        } else {
            window.performClose(sender)
        }
    }

    func focusModalWindow() -> Bool {
        guard let modal = NSApplication.shared.modalWindow else { return false }
        NSApplication.shared.activate(ignoringOtherApps: true)
        modal.makeKeyAndOrderFront(nil)
        return true
    }
}
