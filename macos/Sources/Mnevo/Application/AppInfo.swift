import AppKit

extension AppDelegate {
    @objc func openGuide(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        closePreview()
        panel?.orderOut(nil)
        if helpWindow == nil {
            var guideSettings = settings
            if openShortcutIssue != nil { guideSettings.openShortcut = nil }
            helpWindow = HelpWindowController(
                settings: guideSettings, recording: recording || preview)
            helpWindow?.onClose = { [weak self] in self?.helpWindow = nil }
            helpWindow?.onOpenSettings = { [weak self] in self?.openSettings(nil) }
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        helpWindow?.showWindow(nil)
        helpWindow?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func about(_ sender: Any?) {
        guard !focusModalWindow() else { return }
        closePreview()
        panel?.orderOut(nil)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSMutableAttributedString(
            string: "Local clipboard history for macOS.\n\nGitHub: kxrxh/mnevo",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ])
        credits.addAttribute(
            .link, value: URL(string: "https://github.com/kxrxh/mnevo")!,
            range: (credits.string as NSString).range(of: "kxrxh/mnevo"))
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "Mnevo", .credits: credits,
        ]
        if let url = Bundle.main.url(forResource: "Mnevo", withExtension: "icns"),
            let icon = NSImage(contentsOf: url)
        {
            options[.applicationIcon] = icon
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.keyWindow?.center()
    }
}
